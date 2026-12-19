import Testing
@testable import TigerDuck

struct CourseTeacherTests {

    private static func row(teacher: String, node: String) -> CourseSearchResult {
        CourseSearchResult(
            Semester: "1152", CourseNo: "AI6002301", CourseName: "Deep Learning",
            CourseTeacher: teacher, Dimension: "", CreditPoint: "3", RequireOption: "",
            AllYear: "H", ChooseStudent: 0, Restrict1: "0", Restrict2: "60", CourseTimes: "3",
            PracticalTimes: "0", ClassRoomNo: "TR-313", Node: node, Contents: ""
        )
    }

    private static let rows = [row(teacher: "", node: "M3"), row(teacher: "Wang", node: "R6")]

    @Test func importTakesTheFirstNamedTeacher() {
        let course = CourseDataBuilder.buildSDCourse(from: Self.rows, semester: "1152", fallbackMoodleIdNumber: nil)
        #expect(course.instructor == "Wang")
    }

    @Test @MainActor func addCourseTakesTheFirstNamedTeacher() {
        let courses = AddCourseResults.grouped(["en": Self.rows], language: "en")
        #expect(courses.map(\.instructor) == ["Wang"])
    }
}
