import Foundation
import Testing
@testable import TigerDuck

struct CourseTeacherTests {

    private static func row(teacher: String, node: String, room: String? = "TR-313") -> CourseSearchResult {
        CourseSearchResult(
            Semester: "1152", CourseNo: "AI6002301", CourseName: "Deep Learning",
            CourseTeacher: teacher, Dimension: "", CreditPoint: "3", RequireOption: "",
            AllYear: "H", ChooseStudent: 0, Restrict1: "0", Restrict2: "60", CourseTimes: "3",
            PracticalTimes: "0", ClassRoomNo: room, Node: node, Contents: ""
        )
    }

    private static let rows = [row(teacher: "", node: "M3"), row(teacher: "Wang", node: "R6")]

    @Test func importTakesTheFirstNamedTeacher() {
        let course = CourseDataBuilder.buildSDCourse(from: Self.rows, semester: "1152", fallbackMoodleIdNumber: nil)
        #expect(course.instructor == "Wang")
    }

    @Test("a room of an old list gives way to the one the course query names", arguments: [
        (true, "TR-313", ["1-3": "IB-609"]), (false, "TR-313", [:]), (false, " ", ["1-3": "IB-609"]), (false, nil, ["1-3": "IB-609"]),
    ] as [(Bool, String?, [String: String])])
    func oldListedRooms(isFresh: Bool, queriedRoom: String?, expected: [String: String]) {
        let listed = ListedRooms(byCourse: ["AI6002301": ["1-3": "IB-609"]], isFresh: isFresh)
        let queried = [Self.row(teacher: "Wang", node: "M3", room: queriedRoom)]
        #expect(listed.rooms(of: "AI6002301", queried: queried) == expected)
        #expect(listed.rooms(of: "CS1001301", queried: queried).isEmpty)
    }

    @Test("an old list still gives the room of a period the course query names none for")
    func oldListedRoomsFillGaps() {
        let listed = ListedRooms(byCourse: ["AI6002301": ["1-3": "IB-609", "4-6": "IB-101"]])
        let queried = [Self.row(teacher: "Wang", node: "M3"), Self.row(teacher: "Wang", node: "R6", room: nil)]
        #expect(listed.rooms(of: "AI6002301", queried: queried) == ["4-6": "IB-101"])
    }

    @Test("the course selection list's room goes ahead of the course query's, which fills the periods the list has none for")
    func listedRoomsGoFirst() {
        let course = CourseDataBuilder.buildSDCourse(
            from: [Self.row(teacher: "Wang", node: "M3,M4"), Self.row(teacher: "Wang", node: "R6")],
            semester: "1152", fallbackMoodleIdNumber: nil, rooms: ["1-3": "IB-609", "1-4": "IB-609, IB-609", "2-1": "IB-1"]
        )
        #expect(course.classroomMap == ["1-3": "IB-609", "1-4": "IB-609", "4-6": "TR-313"])
        #expect(course.classroom == "IB-609, TR-313")
        #expect(course.schedule == [1: ["3", "4"], 4: ["6"]])
    }

    @Test("a course with no teacher yet shows a dash in its result line, as course details do") @MainActor
    func addCourseLineWithoutTeacher() throws {
        let course = try #require(AddCourseResults.grouped(["en": [Self.row(teacher: "", node: "M3")]], language: "en").first)
        #expect(course.meta.hasPrefix("AI6002301 · — · 3"))
        #expect(" \n".orDash == "—")
    }

    @Test @MainActor func addCourseTakesTheFirstNamedTeacher() {
        let courses = AddCourseResults.grouped(["en": Self.rows], language: "en")
        #expect(courses.map(\.instructor) == ["Wang"])
    }
}
