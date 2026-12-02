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
    private static let ignoreActivity = String(localized: "class_table_club_ignore_activity")

    private static func center(of element: NSObject, in window: UIWindow) -> CGPoint {
        let frame = element.accessibilityFrame
        return window.convert(CGPoint(x: frame.midX, y: frame.midY), from: window.screen.coordinateSpace)
    }

    private static func longPress(_ element: NSObject, in window: UIWindow) async throws {
        try await fingerTap(at: center(of: element, in: window), in: window, holding: .milliseconds(1200))
    }

    private static func dismissMenu(in window: UIWindow) async throws {
        try await fingerTap(at: CGPoint(x: 8, y: 8), in: window)
        try await waitUntil(timeout: .seconds(5)) {
            let shown = exposedAccessibilityLabels(in: window)
            return !shown.contains(rename) && !shown.contains(clubColor)
        }
        try await Task.sleep(for: .milliseconds(600))
    }

    /// The demo account's class table with its clubs, and the first club activity on it.
    private static func withClubTable(
        look: ClubScreensTests.Look = ClubScreensTests.looks[0],
        _ body: (ClassTableViewModel, UIWindow, ClubOccurrence) async throws -> Void
    ) async throws {
        try await withExclusiveRealDefaults {
            try await withAccessibilityAutomation {
                let signIn = testSignIn
                let saved = (Defaults[.classTableSelectedSemester, for: signIn], Defaults[.courseChangesCache])
                let clubs = DemoScreensTests.Clubs()
                defer {
                    Defaults[.classTableSelectedSemester, for: signIn] = saved.0
                    Defaults[.courseChangesCache] = saved.1
                    Defaults.reset(.ignoredClubActivities)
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
                let window = try ClubScreensTests.show(table, look: look, height: 1100)
                defer { window.isHidden = true }
                let club = try #require(model.grid.clubs.values.joined().first)
                try await waitUntil { accessibilityElement(labeled: TimetableClubBlock.spoken(club), in: window) != nil }
                try await body(model, window, club)
            }
        }
    }

    @Test("a course whose menu was shown before leaves a club's open menu alone")
    func clubMenuKeepsItsRows() async throws {
        try await Self.withClubTable { model, window, club in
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

    @Test("ignoring a club activity from its menu fades its block, and VoiceOver says so", arguments: [
        ClubScreensTests.looks[0], ClubScreensTests.looks[1],
    ])
    func ignoreFromTheMenu(look: ClubScreensTests.Look) async throws {
        try await Self.withClubTable(look: look) { _, window, club in
            let block = try #require(accessibilityElement(labeled: TimetableClubBlock.spoken(club), in: window))
            try await Task.sleep(for: .milliseconds(400))
            let frame = window.convert(block.accessibilityFrame, from: window.screen.coordinateSpace)
            let bar = CGPoint(x: frame.minX + TimetableClubBlock.barWidth / 2, y: frame.midY)
            let shown = try #require(window.picture().brightness(at: bar))
            let towardPage: CGFloat = look.style == .dark ? -1 : 1
            try await Self.longPress(block, in: window)
            try await waitUntil(timeout: .seconds(5)) { accessibilityElement(labeled: Self.ignoreActivity, in: window) != nil }
            window.saveSnapshot(as: "class-table-club-menu-\(look.testDescription)")

            let row = try #require(accessibilityElement(labeled: Self.ignoreActivity, in: window))
            try await fingerTap(at: Self.center(of: row, in: window), in: window)

            var ignored = club
            ignored.isIgnored = true
            try await waitUntil { accessibilityElement(labeled: TimetableClubBlock.spoken(ignored), in: window) != nil }
            // UIKit lays the lift's still image back over the block for a while after the menu closes.
            var faded = false
            for _ in 0..<40 where !faded {
                let first = window.picture().brightness(at: bar)
                try await Task.sleep(for: .milliseconds(300))
                if let first, let second = window.picture().brightness(at: bar) {
                    faded = abs(second - first) < 0.005 && (second - shown) * towardPage > 0.1
                }
            }
            #expect(faded)
            window.saveSnapshot(as: "class-table-club-ignored-\(look.testDescription)")
        }
    }
}
#endif
