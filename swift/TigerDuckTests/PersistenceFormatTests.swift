import Defaults
import Foundation
import Testing
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct PersistenceFormatTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    private var cache: TestCache { TestCache(folders: CacheFolders(root: root)) }

    private func write(_ json: String, _ path: String) throws {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(json.utf8).write(to: url)
    }

    private func json(_ path: String) throws -> Any {
        try JSONSerialization.jsonObject(with: Data(contentsOf: root.appending(path: path)))
    }

    private var language: String {
        LanguageManager.resolvedCourseApiLanguage(appLanguage: Defaults[.appLanguage])
    }

    private static let course = """
        {"courseNo":"CS1001301","courseName":"Intro","instructor":"Lin","credits":3,"classroom":"TR-313",
        "enrolledCount":50,"maxCount":60,"scheduleJSON":"{\\"1\\":[\\"3\\",\\"4\\"]}","moodleIdNumber":"1151CS1001301",
        "semester":"1151","classroomMapJSON":"{\\"1-3\\":\\"TR-313\\"}","skippedDatesJSON":"[\\"2026-09-14\\"]",
        "dimension":"A","allYear":"H","requireOption":"R"}
        """

    @Test("the course files read back a term's courses, the added, hidden and renamed ones and the drops")
    func courseFilesReadTodaysFormat() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write("[\(Self.course)]", "cache/courses_1151_\(language).json")
        try write(#"[{"courseNo":"GE1","courseName":"Mine","instructor":"","credits":2,"classroom":"","enrolledCount":0,"maxCount":0,"scheduleJSON":"{}"}]"#,
                  "persistent/user_added_courses.json")
        try write(#"["1151:EE2"]"#, "persistent/deleted_courses.json")
        try write(#"{"CS1001301":{"\#(language)":"Intro to CS"}}"#, "persistent/course_custom_names.json")
        try write(#"{"1151":["MA3"]}"#, "persistent/selection_dropped.json")
        try write(#"{"1151":["PE4"]}"#, "persistent/server_dropped.json")
        let courses = cache.courses

        let course = try #require(courses.loadCourses(semester: "1151").first)
        #expect(course.courseNo == "CS1001301" && course.instructor == "Lin" && course.credits == 3)
        #expect(course.schedule == [1: ["3", "4"]] && course.classroomMap == ["1-3": "TR-313"])
        #expect(course.skippedDates == ["2026-09-14"] && course.requireOption == "R")
        #expect(course.customName == "Intro to CS")
        let added = try #require(courses.loadUserAddedCourses().first)
        #expect(added.courseNo == "GE1" && added.moodleIdNumber == nil)
        #expect(added.semester == CourseSelectionService.currentSemesterCode())
        #expect(courses.loadDeletedCourseNos() == ["1151:EE2"])
        #expect(courses.loadSelectionDroppedNos() == ["1151": ["MA3"]])
        #expect(courses.loadServerDroppedNos(semester: "1151") == ["PE4"])

        courses.saveCourses([course], semester: "1151", for: testSignIn)
        let saved = try #require(try json("cache/courses_1151_\(language).json") as? [[String: Any]]).first
        #expect(saved?["scheduleJSON"] as? String == #"{"1":["3","4"]}"#)
        #expect(saved?["semester"] as? String == "1151" && saved?["moodleIdNumber"] as? String == "1151CS1001301")
        #expect(saved.map { Set($0.keys) } == Self.courseFields)
    }

    private static let courseFields: Set<String> = [
        "courseNo", "courseName", "instructor", "credits", "classroom", "enrolledCount", "maxCount", "scheduleJSON",
        "moodleIdNumber", "semester", "classroomMapJSON", "skippedDatesJSON", "dimension", "allYear", "requireOption",
    ]

    @Test("the imported class table file reads back its owner, people and terms, and saves the same field names")
    func importedClassTableFileReadsTodaysFormat() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let path = "persistent/imported_class_tables.json"
        try write(#"""
            {"owner":"B11000001","people":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","studentId":"B11000002",
            "nickname":"Amy","importedAt":800000000,"sharedAt":null,
            "terms":[{"semester":"1151","courseNos":["CS1001301"],"courses":[\#(Self.course)]}]}]}
            """#, path)
        let file = ImportedClassTableFile(url: root.appending(path: path))

        guard case .contents(let contents) = file.load() else {
            Issue.record("the imported class table file did not read")
            return
        }
        let person = try #require(contents.people.first)
        #expect(contents.owner == "B11000001" && person.studentId == "B11000002" && person.nickname == "Amy")
        #expect(person.id == UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF") && person.sharedAt == nil)
        #expect(person.importedAt == Date(timeIntervalSinceReferenceDate: 800_000_000))
        let term = try #require(person.terms.first)
        #expect(term.semester == "1151" && term.courseNos == ["CS1001301"])
        #expect(term.courses.first?.toSDCourse().schedule == [1: ["3", "4"]])

        #expect(file.save(contents))
        let saved = try #require(try json(path) as? [String: Any])
        let savedPerson = try #require((saved["people"] as? [[String: Any]])?.first)
        let savedTerm = try #require((savedPerson["terms"] as? [[String: Any]])?.first)
        #expect(saved["owner"] as? String == "B11000001")
        #expect(Set(savedPerson.keys) == ["id", "studentId", "nickname", "importedAt", "terms"])
        #expect(savedPerson["importedAt"] as? Double == 800_000_000)
        #expect(Set(savedTerm.keys) == ["semester", "courseNos", "courses"])
        #expect((savedTerm["courses"] as? [[String: Any]])?.first.map { Set($0.keys) } == Self.courseFields)
    }

    @Test("a course name map from before names per language is read as the current language's")
    func flatCourseNamesMigrate() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write(#"{"CS1001301":"Mine"}"#, "persistent/course_custom_names.json")

        #expect(cache.courses.loadCourseCustomNames() == ["CS1001301": [language: "Mine"]])
        #expect(try json("persistent/course_custom_names.json") as? [String: [String: String]] == ["CS1001301": [language: "Mine"]])
    }

    @Test("the assignment files read back the assignments, their marks and the calendar's events")
    func assignmentFilesReadTodaysFormat() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write(#"""
            [{"assignmentId":"1","courseNo":"CS1001301","courseName":"Intro","title":"HW 1","dueDate":800000000,
            "isCompleted":false,"moodleUrl":"https://moodle2.ntust.edu.tw/mod/assign/view.php?id=9","cutoffDate":800086400,
            "submittedAt":null,"originalDueDate":null,"extensionDueDate":800172800,"semester":"1151"},
            {"assignmentId":"2","courseNo":"EE2","courseName":"Circuits","title":"Lab","dueDate":800000000,"isCompleted":true}]
            """#, "cache/assignments.json")
        try write(#"["1"]"#, "persistent/archived_assignments.json")
        try write(#"["2"]"#, "persistent/locally_completed_assignments.json")
        try write(#"["1151:EE2"]"#, "persistent/ignored_courses.json")
        try write(#"{"3":800000000}"#, "cache/closed_unsubmitted_assignments.json")
        try write(#"[{"eventId":"moodle-1","title":"HW 1","date":800000000,"sourceRaw":"moodle"}]"#, "cache/calendar_events.json")
        let store = cache.assignments

        let assignments = store.loadAssignments(semester: "1151")
        let first = try #require(assignments.first { $0.assignmentId == "1" })
        #expect(first.isArchived && first.cutoffDate == Date(timeIntervalSinceReferenceDate: 800_086_400))
        #expect(first.extensionDueDate == Date(timeIntervalSinceReferenceDate: 800_172_800))
        let second = try #require(assignments.first { $0.assignmentId == "2" })
        #expect(second.isIgnoredByCourse && second.isCompleted)
        #expect(!second.isArchived && !second.isLocallyCompleted)
        #expect(store.loadClosedUnsubmittedAssignments() == ["3": Date(timeIntervalSinceReferenceDate: 800_000_000)])
        #expect(store.loadCalendarEvents().map(\.eventId) == ["moodle-1"])
        #expect(store.loadCalendarEvents().first?.source == .moodle)

        store.saveAssignments(assignments, for: testSignIn)
        let saved = try #require(try json("cache/assignments.json") as? [[String: Any]])
        #expect(saved.first { $0["assignmentId"] as? String == "2" }?["dueDate"] as? Double == 800_000_000)
        #expect(saved.first { $0["assignmentId"] as? String == "1" }?["semester"] as? String == "1151")
    }

    @Test("an undated assignment reads back without a due date, also after an extension gave it one and was taken back")
    func undatedAssignmentRoundTrips() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let original = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let extended = Date(timeIntervalSinceReferenceDate: 800_172_800)
        try write(#"""
            [{"assignmentId":"1","courseNo":"CS1001301","courseName":"Intro","title":"HW 1","dueDate":800172800,
            "isCompleted":false,"cutoffDate":null,"submittedAt":null,"originalDueDate":800000000,
            "extensionDueDate":800172800,"semester":"1151"},
            {"assignmentId":"2","courseNo":"CS1001301","courseName":"Intro","title":"Lab","dueDate":800000000,"isCompleted":false}]
            """#, "cache/assignments.json")
        let store = cache.assignments

        let dated = store.loadAssignments(semester: "1151")
        #expect(dated.map(\.dueDate) == [extended, original])
        #expect(dated.map(\.originalDueDate) == [original, original])

        store.saveAssignments(dated + [
            SDAssignment(assignmentId: "3", courseNo: "CS1001301", courseName: "Intro", title: "Notes", dueDate: nil),
            SDAssignment(
                assignmentId: "4", courseNo: "CS1001301", courseName: "Intro", title: "Essay", dueDate: nil,
                extensionDueDate: extended
            ),
        ], for: testSignIn)
        let saved = try #require(try json("cache/assignments.json") as? [[String: Any]])
        #expect(saved.filter { $0["dueDate"] == nil }.map { $0["assignmentId"] as? String } == ["3"])
        #expect(saved.filter { $0["originalDueDate"] == nil }.map { $0["assignmentId"] as? String } == ["3", "4"])

        let loaded = store.loadAssignments(semester: "1151")
        #expect(loaded.map(\.dueDate) == [extended, original, nil, extended])
        let essay = try #require(loaded.last)
        essay.extend(to: nil)
        #expect(essay.dueDate == nil)
    }

    @Test("the colour file reads back the colour map and the picks")
    func colourFilesReadTodaysFormat() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write(#"{"CS1001301":16711680}"#, "persistent/course_color_map.json")
        try write(#"["CS1001301"]"#, "persistent/picked_course_colors.json")

        #expect(cache.colors.loadCourseColorMapIfReadable() == ["CS1001301": 0xFF0000])
        #expect(cache.colors.loadPickedCourseColors() == ["CS1001301"])
    }

    @Test("the Moodle files read back the course id map, the enrolled course ids and a course page's answer")
    func moodleFilesReadTodaysFormat() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write(#"{"1151CS1001301":7}"#, "persistent/moodle_course_id_map.json")
        try write(#"[7,900]"#, "persistent/moodle_enrolled_course_ids.json")
        try write(#"{"fetchedAt":800000000,"value":[1,2]}"#, "cache/moodle/B11000001/forums-7.json")

        #expect(cache.moodle.lookupMoodleCourseId(idnumber: "1151CS1001301") == 7)
        #expect(cache.moodle.loadEnrolledMoodleCourseIds() == [7, 900])
        let page = try #require(cache.moodle.loadMoodleData([Int].self, name: "forums-7", account: "B11000001"))
        #expect(page.value == [1, 2] && page.fetchedAt == Date(timeIntervalSinceReferenceDate: 800_000_000))
        #expect(cache.moodle.moodleFilesDir.standardizedFileURL.path == root.appending(path: "Moodle").standardizedFileURL.path)
    }

    @Test("the transcript and the bulletin list read back from their files")
    func scoreAndBulletinFilesReadTodaysFormat() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let report = try String(decoding: JSONEncoder().encode(ScoreReport.empty), as: UTF8.self)
        try write(#"{"report":\#(report),"cachedAt":1700000000}"#, "cache/score_report_B11000001.json")
        try write("[]", "cache/bulletin_summaries.json")

        let read = try #require(cache.scores.loadScoreReport(studentId: "B11000001"))
        #expect(read.report == .empty && read.cachedAt == Date(timeIntervalSince1970: 1_700_000_000))
        #expect(cache.bulletins.loadBulletinSummaries().isEmpty)
        cache.scores.invalidateScoreReport(studentId: "B11000001")
        #expect(cache.scores.loadScoreReport(studentId: "B11000001") == nil)
    }
}
