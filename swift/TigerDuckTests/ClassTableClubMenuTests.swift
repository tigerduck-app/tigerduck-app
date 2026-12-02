#if os(iOS)
import Defaults
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct ClassTableClubMenuTests {
    private static let rename = String(localized: "class_table_rename_title")
    private static let delete = String(localized: "class_table_delete")
    private static let stopIgnoring = String(localized: "class_table_ignore_assignments_undo")
    private static let clubColor = String(localized: "class_table_club_color_picker_title")

    private static func longPress(_ element: NSObject, in window: UIWindow) async throws {
        let frame = element.accessibilityFrame
        let point = window.convert(CGPoint(x: frame.midX, y: frame.midY), from: window.screen.coordinateSpace)
        try await fingerTap(at: point, in: window, holding: .milliseconds(1200))
    }

    private static func dismissMenu(in window: UIWindow) async throws {
        try await fingerTap(at: CGPoint(x: 8, y: 8), in: window)
        try await waitUntil(timeout: .seconds(5)) {
            let shown = exposedAccessibilityLabels(in: window)
            return !shown.contains(rename) && !shown.contains(clubColor)
        }
        try await Task.sleep(for: .milliseconds(600))
    }

    @Test("a course whose menu was shown before leaves a club's open menu alone")
    func clubMenuKeepsItsRows() async throws {
        try await withExclusiveRealDefaults {
            try await withAccessibilityAutomation {
                let signIn = testSignIn
                let saved = (Defaults[.classTableSelectedSemester, for: signIn], Defaults[.courseChangesCache])
                let clubs = DemoScreensTests.Clubs()
                defer {
                    Defaults[.classTableSelectedSemester, for: signIn] = saved.0
                    Defaults[.courseChangesCache] = saved.1
                    clubs.remove()
                }
                let folder = DemoAccountTests.Folder()
                try clubs.write(DemoAccountTests.account(folder, courseChanges: { Defaults[.courseChangesCache] = $0 }))
                let model = ClassTableViewModel(
                    courses: folder.cache.courses, importedTables: folder.classmates, clubs: clubs.feed
                )
                let term = SchoolTerms.current
                SchoolAccountKeys.pickSemester(term, for: signIn)
                model.pickSemester(term, for: signIn)
                model.reloadFromCache()
                model.grid.showClubs(on: (1...7).map { ClassTableViewModel.nextDate(onWeekday: $0, from: AppClock.now()) })
                let table = ScrollView { VStack { TimetableGridView(viewModel: model); Spacer(minLength: 0) } }
                    .padding(.top, 60)
                    .environment(AppPreferences())
                let window = try ClubScreensTests.show(table, look: ClubScreensTests.looks[0], height: 1100)
                defer { window.isHidden = true }
                let club = try #require(model.grid.clubs.values.joined().first)
                try await waitUntil { accessibilityElement(labeled: TimetableClubBlock.spoken(club), in: window) != nil }
                let pressed = try #require(model.courses.first { $0.displayName == "Data Structures" })
                let courseCell = try #require(exposedAccessibilityElements(in: window).first {
                    $0.accessibilityLabel?.contains(pressed.displayName) == true
                })
                let clubBlock = try #require(accessibilityElement(labeled: TimetableClubBlock.spoken(club), in: window))
                try await Task.sleep(for: .milliseconds(400))

                try await Self.longPress(courseCell, in: window)
                try await waitUntil(timeout: .seconds(5)) { exposedAccessibilityLabels(in: window).contains(Self.rename) }
                try await Self.dismissMenu(in: window)
                try await Self.longPress(clubBlock, in: window)
                try await waitUntil(timeout: .seconds(5)) { exposedAccessibilityLabels(in: window).contains(Self.clubColor) }
                window.saveSnapshot(as: "class-table-menu-club")
                model.editor.ignoredAssignmentCourses.insert(
                    CourseStore.Tombstone.key(semester: model.currentSemester, courseNo: pressed.courseNo)
                )
                try await Task.sleep(for: .seconds(1))

                // Rows an open menu is about to cross-fade in count too: hidden views are read.
                let shown = Set(exposedAccessibilityLabels(in: window))
                #expect(shown.contains(Self.clubColor))
                #expect(shown.isDisjoint(with: [Self.rename, Self.delete, Self.stopIgnoring]), "\(shown)")
                try await Self.dismissMenu(in: window)
            }
        }
    }
}
#endif
