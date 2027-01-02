#if os(iOS)
import Defaults
import SwiftUI
import Testing
import TigerDuckCore
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct ClassTableMenuScreenTests {
    private static let pickColor = String(localized: "class_table_pick_color")

    private static func course(_ number: String, _ name: String, monday periods: [String], term: String) -> SDCourse {
        SDCourse(
            courseNo: number, courseName: name, classroom: "TR-313", schedule: [1: periods], semester: term,
            classroomMap: Dictionary(uniqueKeysWithValues: periods.map { ("1-\($0)", "TR-313") })
        )
    }

    /// The table reloads from its store on any data change, so the test gives it a store of its own.
    private static func withTable(_ body: (ClassTableViewModel) async throws -> Void) async throws {
        try await withExclusiveRealDefaults {
            try await withAccessibilityAutomation {
                let signIn = testSignIn
                let storedPick = Defaults[.classTableSelectedSemester, for: signIn]
                let root = FileManager.default.temporaryDirectory.appending(path: "ClassTableMenuScreens-\(UUID().uuidString)")
                defer {
                    Defaults[.classTableSelectedSemester, for: signIn] = storedPick
                    try? FileManager.default.removeItem(at: root)
                }
                let store = CourseStore(folders: CacheFolders(root: root))
                let people = ImportedClassTableStore(fileURL: root.appending(path: "imported.json"), signedInStudentId: { nil })
                let model = ClassTableViewModel(courses: store, importedTables: people)
                let term = SchoolTerms.ofClasses
                let courses = [
                    course("TEST0600", "Calculus", monday: ["1"], term: term),
                    course("TEST0601", "Algebra", monday: ["3", "4"], term: term),
                    course("TEST0602", "Botany", monday: ["3", "4"], term: term),
                    course("TEST0603", "Chemistry", monday: ["6", "7"], term: term),
                    course("TEST0604", "Drawing", monday: ["7", "8"], term: term),
                    course("TEST0605", "Economics", monday: ["8", "9"], term: term),
                ]
                for course in courses { store.apply(.addByHand(course, semester: term), for: signIn) }
                SchoolAccountKeys.pickSemester(term, for: signIn)
                model.pickSemester(term, for: signIn)
                model.reloadFromCache()
                try await body(model)
            }
        }
    }

    private static func show(_ model: ClassTableViewModel, look: ClubScreensTests.Look) throws -> UIWindow {
        let table = ScrollView { VStack { TimetableGridView(viewModel: model); Spacer(minLength: 0) } }
            .padding(.top, 60)
            .environment(AppPreferences())
        return try ClubScreensTests.show(table, look: look, height: 1100)
    }

    private static func element(naming name: String, in window: UIWindow) -> NSObject? {
        exposedAccessibilityElements(in: window).first { $0.accessibilityLabel?.contains(name) == true }
    }

    private static func waitForTable(in window: UIWindow) async throws {
        try await waitUntil {
            element(naming: "Botany", in: window) != nil && element(naming: "Economics", in: window) != nil
                && window.descendants(ofType: ContextMenuAnchorView.self).count >= 4
        }
        try await Task.sleep(for: .milliseconds(400))
    }

    @Test("a course's menu: rename, recolor, ignore assignments and delete", arguments: ClubScreensTests.looks.prefix(2))
    func courseMenu(look: ClubScreensTests.Look) async throws {
        try await Self.withTable { model in
            let window = try Self.show(model, look: look)
            defer { window.hideClosingMenus() }
            try await Self.waitForTable(in: window)
            let frame = try #require(Self.element(naming: "Calculus", in: window)).accessibilityFrame
            let center = window.convert(CGPoint(x: frame.midX, y: frame.midY), from: window.screen.coordinateSpace)

            try await fingerTap(at: center, in: window, holding: .milliseconds(1200))
            let rows = ["class_table_rename_title", "course_color_picker_title", "assignment_ignore_course", "class_table_delete"]
                .map { String(localized: String.LocalizationValue($0)) }
            try await waitUntil(timeout: .seconds(5)) { Set(exposedAccessibilityLabels(in: window)).isSuperset(of: rows) }
            try await Task.sleep(for: .milliseconds(500))
            window.saveSnapshot(as: "class-table-menu-course-\(look.testDescription)")

            try await window.tapBesideMenu()
            try await waitUntil(timeout: .seconds(5)) { Set(exposedAccessibilityLabels(in: window)).isDisjoint(with: rows) }
        }
    }

    @Test("two courses in one period: a titled group per course, each with its color dot", arguments: ClubScreensTests.looks.prefix(2))
    func pairMenu(look: ClubScreensTests.Look) async throws {
        try await Self.withTable { model in
            let window = try Self.show(model, look: look)
            defer { window.hideClosingMenus() }
            try await Self.waitForTable(in: window)
            let frame = try #require(Self.element(naming: "Botany", in: window)).accessibilityFrame
            let center = window.convert(CGPoint(x: frame.midX, y: frame.midY), from: window.screen.coordinateSpace)

            try await fingerTap(at: center, in: window, holding: .milliseconds(1200))
            try await waitUntil(timeout: .seconds(5)) { exposedAccessibilityLabels(in: window).contains(Self.pickColor) }
            try await Task.sleep(for: .milliseconds(500))
            window.saveSnapshot(as: "class-table-menu-pair-\(look.testDescription)")

            let shown = exposedAccessibilityLabels(in: window)
            #expect(Set(shown).isSuperset(of: ["Algebra", "Botany", Self.pickColor]), "\(shown)")
            try await window.tapBesideMenu()
            try await waitUntil(timeout: .seconds(5)) { !exposedAccessibilityLabels(in: window).contains(Self.pickColor) }
        }
    }

    @Test("a course's Delete asks, works while its term shows, and does nothing once the table moved to another term")
    func rowKeepsItsTerm() async throws {
        try await Self.withTable { model in
            @MainActor func delete(_ courseNo: String) throws -> ContextMenuRow {
                let course = try #require(model.courses.first { $0.courseNo == courseNo })
                return try #require(TimetableCourseMenu.rows(course, editor: model.editor).last)
            }
            try delete("TEST0601").perform()
            let asked = try #require(model.editor.dialogs.courseToDelete)
            #expect(model.courses.contains { $0.courseNo == "TEST0601" })
            model.editor.confirmDelete(.init(course: asked.course, term: asked.term, signIn: endedTestSignIn))
            #expect(model.courses.contains { $0.courseNo == "TEST0601" }, "asked of an account since signed out")
            model.editor.confirmDelete(asked)
            #expect(!model.courses.contains { $0.courseNo == "TEST0601" })

            model.editor.dialogs.courseToDelete = nil
            let stale = try delete("TEST0600")
            model.pickSemester(AcademicTerm.previousRegularCode(model.currentSemester), for: testSignIn)
            stale.perform()
            #expect(model.editor.dialogs.courseToDelete == nil)
            #expect(!model.editor.deletedCourseNos.contains { $0.contains("TEST0600") })
        }
    }

    @Test("a lane's long press acts on that lane's course, though every lane covers the cell")
    func laneMenus() async throws {
        try await Self.withTable { model in
            let window = try Self.show(model, look: ClubScreensTests.looks[0])
            defer { window.hideClosingMenus() }
            try await Self.waitForTable(in: window)
            let anchor = try #require(window.descendants(ofType: ContextMenuAnchorView.self).first)
            let page = try #require(anchor.hostView)
            let cell = try #require(Self.element(naming: "Chemistry", in: window)).accessibilityFrame
            let cluster = window.convert(cell, from: window.screen.coordinateSpace)

            @MainActor func renamed(atHeight fraction: CGFloat) throws -> String? {
                let point = CGPoint(x: cluster.minX + cluster.width * 0.25, y: cluster.minY + cluster.height * fraction)
                let pressed = try #require(ContextMenuHost.anchor(at: page.convert(point, from: window), in: page))
                try #require(pressed.sections.first?.rows.first).perform()
                return model.editor.dialogs.courseToRename?.courseNo
            }

            #expect(try renamed(atHeight: 0.1) == "TEST0603")
            #expect(try renamed(atHeight: 0.9) == "TEST0605")
        }
    }
}
#endif
