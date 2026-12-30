import Testing
@testable import TigerDuck

struct MoodlePersonNameTests {
    @Test(arguments: [
        ("B11399001 @ Tiger Duck", "Tiger Duck", "B11399001"),
        ("B11399001@塔克", "塔克", "B11399001"),
        ("Tiger Duck B11399001@", "Tiger Duck", "B11399001"),
        (" 塔克  B11399001@ ", "塔克", "B11399001"),
        ("B11399001@", "B11399001@", "B11399001"),
        ("Tiger Duck@", "Tiger Duck@", "Tiger Duck"),
        ("@ Tiger Duck", "Tiger Duck", nil),
        ("Tiger Duck", "Tiger Duck", nil),
    ] as [(String, String, String?)])
    func readsTheNameAndTheStudentId(fullName: String, name: String, studentId: String?) {
        #expect(MoodlePersonName.displayName(fullName) == name)
        #expect(MoodlePersonName.studentId(fullName) == studentId)
    }

    @Test("a member's avatar goes by the full name alone, as a post by them does", arguments: ["塔克", "B11399001 @ 塔克"])
    func avatarStudentId(fullName: String) {
        let member = MoodleMembersPinMyselfTests.member(1, fullName, idNumber: "T0001")
        #expect(member.studentId == "T0001")
        #expect(member.studentIdInName == MoodlePersonName.studentId(fullName))
    }
}
