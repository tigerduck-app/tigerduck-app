import Defaults
import Foundation
import SwiftUI
import Testing
@testable import TigerDuck

@MainActor
struct WithdrawnCourseTests {
    private static let term = "1151"

    private final class Folder {
        let url = FileManager.default.temporaryDirectory.appending(path: "WithdrawnCourseTests-\(UUID().uuidString)")
        var folders: CacheFolders { CacheFolders(root: url) }

        deinit { try? FileManager.default.removeItem(at: url) }
    }

    private static func course(_ courseNo: String, _ schedule: [Int: [String]] = [:], name: String? = nil) -> SDCourse {
        SDCourse(courseNo: courseNo, courseName: name ?? courseNo, credits: 3, classroom: "TR-313", schedule: schedule, semester: term)
    }

    private static func stores(
        _ folder: Folder, taken: [SDCourse] = [], addedByHand: [SDCourse] = []
    ) -> (courses: CourseStore, withdrawn: WithdrawnCourseStore) {
        let courses = CourseStore(folders: folder.folders)
        courses.saveCourses(taken, semester: term, for: testSignIn)
        courses.saveUserAddedCourses(addedByHand, for: testSignIn)
        return (courses, WithdrawnCourseStore(folders: folder.folders, courses: courses))
    }

    @Test("a withdrawn course is kept as the term held it, one it never held as another source tells it, and neither twice")
    func keepsWhatTheTermHeld() {
        let folder = Folder()
        let (courses, withdrawn) = Self.stores(folder, taken: [Self.course("MA1", name: "Held")])

        withdrawn.keep(["MA1", "CS2", "PE3"], semester: Self.term, known: [Self.course("MA1", name: "Told"), Self.course("CS2")], for: testSignIn)
        #expect(withdrawn.load(semester: Self.term).map(\.courseNo) == ["CS2"])

        courses.dropWithdrawn(["MA1"], semester: Self.term, for: testSignIn)
        withdrawn.keep(["MA1"], semester: Self.term, known: [Self.course("MA1", name: "Told")], for: testSignIn)

        let kept = withdrawn.load(semester: Self.term)
        #expect(kept.map(\.courseName) == ["CS2", "Held"])
        #expect(kept.map(\.isWithdrawn) == [true, true])
        #expect(withdrawn.load(semester: "1142").isEmpty)
        #expect(courses.loadCourses(semester: Self.term).isEmpty)
    }

    @Test("one the student takes again under the same number is not withdrawn")
    func takenAgain() {
        let folder = Folder()
        let (courses, withdrawn) = Self.stores(folder)
        withdrawn.keep(["MA1", "CS2"], semester: Self.term, known: [Self.course("MA1"), Self.course("CS2")], for: testSignIn)

        courses.apply(.addByHand(Self.course("MA1"), semester: Self.term), for: testSignIn)

        #expect(withdrawn.load(semester: Self.term).map(\.courseNo) == ["CS2"])
    }

    @Test("a fetch's details replace the kept ones, unless the term was reset or the account left meanwhile")
    func lookedUpDetails() {
        let folder = Folder()
        let (courses, withdrawn) = Self.stores(folder)
        let token = courses.editToken
        withdrawn.keep(["MA1"], semester: Self.term, known: [Self.course("MA1", name: "Old")], for: testSignIn)

        func save(_ name: String, for signIn: SignIn) {
            withdrawn.saveLookedUp(
                [Self.course("MA1", name: name)], semester: Self.term, display: courses.currentDisplay(), since: token, for: signIn
            )
        }
        save("Departed", for: endedTestSignIn)
        #expect(withdrawn.load(semester: Self.term).map(\.courseName) == ["Old"])
        save("New", for: testSignIn)
        #expect(withdrawn.load(semester: Self.term).map(\.courseName) == ["New"])

        courses.apply(.resetTerm(Self.term), for: testSignIn)
        withdrawn.forget(semester: Self.term, for: testSignIn)
        save("Late", for: testSignIn)
        #expect(withdrawn.load(semester: Self.term).isEmpty)
    }

    @Test("it takes the periods the classes taken leave free, the first of two a period both had, and counts no credits")
    func gridSlots() {
        let grid = ClassTableGrid()
        grid.show(
            [Self.course("CS1", [2: ["3", "4"]])],
            withdrawn: [
                Self.withdrawnCourse("MA1", [2: ["4", "6"], 3: ["3", "4"]]), Self.withdrawnCourse("PE2", [3: ["4", "6"], 6: ["2"]]),
            ]
        )
        let periods = grid.activePeriods(withClubs: false).map(\.id)
        func shown(_ weekday: Int, _ period: String) -> String? {
            guard let index = periods.firstIndex(of: period),
                  case let .solo(course, span) = grid.cellRole(weekday: weekday, periodIndex: index, withClubs: false)
            else { return nil }
            return "\(course.courseNo) \(span)"
        }

        #expect(shown(2, "3") == "CS1 2")
        #expect(shown(2, "6") == "MA1 1")
        #expect(shown(3, "3") == "MA1 2")
        #expect(shown(3, "6") == "PE2 1")
        #expect(shown(6, "2") == "PE2 1")
        #expect(grid.activeWeekdays(withClubs: false) == [1, 2, 3, 4, 5, 6])
        #expect(grid.totalCredits == 3)
    }

    private static func withdrawnCourse(_ courseNo: String, _ schedule: [Int: [String]]) -> SDCourse {
        let course = course(courseNo, schedule)
        course.isWithdrawn = true
        return course
    }

    private static func withTermShown(_ body: @MainActor (HeldScheduleDisplay) async throws -> Void) async throws {
        try await withExclusiveRealDefaults {
            let display = HeldScheduleDisplay()
            let saved = Defaults[.classTableSelectedSemester]
            defer {
                display.restore()
                Defaults[.classTableSelectedSemester, for: testSignIn] = saved
            }
            Defaults[.classTableSelectedSemester, for: testSignIn] = term
            try await body(display)
        }
    }

    #if os(iOS)
    @Test("the exported picture draws them while the option is on, and is the class table without them while it is off")
    func exportedPicture() async throws {
        try await Self.withTermShown { display in
            let folder = Folder()
            let (courses, withdrawn) = Self.stores(folder, taken: [Self.course("CS1", [2: ["3", "4"]])])
            @MainActor func picture(_ name: String) throws -> Data? {
                let model = ClassTableViewModel(courses: courses, withdrawn: withdrawn)
                model.reloadFromCache()
                let view = ClassTableExportView(viewModel: model, owner: nil, differentiateWithoutColor: false)
                let rendered = ImageRenderer(content: view.environment(AppPreferences())).uiImage
                let image = try #require(rendered)
                image.saveSnapshot(as: "export-\(name)")
                return image.pngData()
            }
            display.set(.withdrawnCourses, true)
            let without = try picture("without")
            withdrawn.keep(["MA1"], semester: Self.term, known: [Self.course("MA1", [3: ["3", "4"]])], for: testSignIn)

            #expect(try picture("on") != without)
            display.set(.withdrawnCourses, false)
            #expect(try picture("off") == without)
        }
    }
    #endif

    @Test("the class table shows them as the option is turned on, and not one taken off it; its menu only takes it off")
    func classTable() async throws {
        try await Self.withTermShown { display in
            display.set(.withdrawnCourses, false)
            let folder = Folder()
            let (courses, withdrawn) = Self.stores(folder)
            withdrawn.keep(["MA1", "CS2"], semester: Self.term, known: [Self.course("MA1", [1: ["3"]]), Self.course("CS2")], for: testSignIn)
            let model = ClassTableViewModel(courses: courses, withdrawn: withdrawn)
            model.reloadFromCache()
            #expect(model.grid.withdrawn.isEmpty && !model.hasGrid)

            display.set(.withdrawnCourses, true)
            try await waitUntil { model.grid.withdrawn.count == 2 }
            #expect(model.hasGrid && model.courses.isEmpty)
            let shown = try #require(model.grid.withdrawn.first { $0.courseNo == "MA1" })
            #expect(TimetableCourseMenu.rows(shown, editor: model.editor).map(\.title) == [String(localized: "class_table_delete")])

            let opened = ClassTableViewModel(courses: courses, withdrawn: withdrawn)
            opened.loader.load()
            #expect(opened.grid.withdrawn.count == 2)

            model.selectCourse(shown, weekday: 1, periodId: "3")
            #expect(model.selection.course?.isWithdrawn == true && model.selection.date == nil)

            model.editor.deleteCourse(shown, shownIn: Self.term)
            try await waitUntil { model.grid.withdrawn.map(\.courseNo) == ["CS2"] }
        }
    }

    @Test(
        "an upload names them apart: a roster always, empty too, and any other list only with one in it",
        arguments: [(true, [], [String]()), (true, ["MA1"], ["MA1"]), (false, [], nil), (false, ["MA1"], ["MA1"])]
            as [(Bool, [String], [String]?)]
    )
    func upload(isRoster: Bool, withdrawn: [String], sent: [String]?) throws {
        let request = SchoolDataUploader.courseUploadRequest(
            [Self.course("CS1")], semester: Self.term, rosterTerms: isRoster ? [Self.term] : nil, withdrawn: withdrawn.map { Self.course($0) }
        )
        let body = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])

        #expect((body["courses"] as? [[String: Any]])?.compactMap { $0["course_no"] as? String } == ["CS1"])
        #expect((body["withdrawn_courses"] as? [[String: Any]])?.compactMap { $0["course_no"] as? String } == sent)
    }

    @Test("an upload goes out again once one is in it, and not for the empty list an earlier version left out")
    func uploadFingerprint() {
        func fingerprint(_ withdrawn: [String]?) -> String {
            var request = SchoolDataUploader.courseUploadRequest([Self.course("CS1")], semester: Self.term, rosterTerms: [Self.term])
            request.withdrawnCourses = withdrawn.map { courseNos in
                SchoolDataUploader.courseUploadRequest(courseNos.map { Self.course($0) }, semester: Self.term).courses
            }
            return PushCoordinator.fingerprint(of: request)
        }

        #expect(fingerprint([]) == fingerprint(nil))
        #expect(fingerprint(["MA1", "PE2"]) == fingerprint(["PE2", "MA1"]))
        #expect(fingerprint(["MA1"]) != fingerprint(nil))
    }

    @Test("another device's mark is read from a dropped row of the term, not from one course selection has listed since")
    func serverRows() {
        let rows: [[String: Any]] = [
            ["course_no": "MA1", "enrollment_status": "dropped", "withdrawn": true, "moodle_id": "1151MA1", "course_name": "Calculus"],
            ["course_no": "CS2", "enrollment_status": "dropped", "withdrawn": false],
            ["course_no": "PE3", "enrollment_status": "dropped", "withdrawn": true, "moodle_id": "1142PE3"],
            ["course_no": "GE4", "enrollment_status": "dropped", "withdrawn": true],
        ]

        let read = CourseServerRows.withdrawnOnServer(rows, semester: Self.term, dropped: ["MA1", "CS2", "PE3"])

        #expect(read.map(\.courseNo) == ["MA1"])
        #expect(read.first?.courseName == "Calculus")
    }
}
