import Foundation
import Testing
@testable import TigerDuck

struct CourseSelectionServiceTests {
    @Test("the list's course numbers are read, courses taken at NTU and NTNU too")
    func courseNosInTheList() {
        let html = """
        <table>
        <tr><th>課程代碼</th><th>課程名稱</th></tr>
        <tr>
            <td>CS1010001</td><td>程式設計</td>
        </tr>
        <tr><td>3CS1010002</td><td>離散數學</td></tr>
        <tr><td>3N1010003</td><td>機器學習</td></tr>
        <tr><td>3T1010004</td><td>教育心理學</td></tr>
        <tr><td>A1010005</td><td>不是課號</td></tr>
        <tr><td>12</td><td>總學分</td></tr>
        </table>
        """
        #expect(CourseSelectionService.courses(inListPage: html).enrolled == ["CS1010001", "3CS1010002", "3N1010003", "3T1010004"])
    }

    @Test("a course is withdrawn from only when a cell of its row is the note, not when a remark, a link, a comment or the menu names the round",
          arguments: [
              ("二次退選", true), ("\n    <span class=\"text-danger\">&#20108;次退選</span>&nbsp;\n", true), ("", false),
              ("本課程不得二次退選", false), ("<a href=\"/TwoSub/E01\">二次退選</a>", false), ("<A HREF=\"/TwoSub/E01\">二次退選</A>", false), ("<!-- 二次退選 -->", false),
          ])
    func withdrawnCourseInTheList(note: String, isWithdrawn: Bool) {
        let html = """
        <li> <a Style="font-size:18px;" href="/TwoSub/E01/Announcement">二次退選</a></li>
        <table>
        <tr><td align="center">課碼</td><td align="center">課程名稱</td><td align="center">備註</td></tr>
        <tr>
            <td>CS1010001 </td><td> 程式設計 </td><td></td>
        </tr>
        <tr>
            <td>MA1010002 </td><td> 微積分 </td><td>\(note)</td>
        </tr>
        <tr><td>EE1010003 </td><td> 電路學 </td><td></td></tr>
        </table>
        """
        let courses = CourseSelectionService.courses(inListPage: html)
        #expect(courses.enrolled == (isWithdrawn ? ["CS1010001", "EE1010003"] : ["CS1010001", "MA1010002", "EE1010003"]))
        #expect(courses.withdrawn == (isWithdrawn ? ["MA1010002"] : []))
    }

    @Test("a course number is a head of 3 and two letters, two letters, or 3 and one letter, then 6 or 7 letters or digits",
          arguments: [
              ("CS1010001", true), ("CS101001", true), ("3CS1010002", true), ("3N1010003", true), ("3T101004", true),
              ("3NG115701", true), ("N1010003", false), ("CS10100", false), ("3N10100030", false), ("cs1010001", false),
              ("CS1010-01", false),
          ])
    func shape(text: String, isCourseNo: Bool) {
        #expect(CourseSelectionService.isCourseNo(text[...]) == isCourseNo)
    }

    @Test("the menu names the next term's list by its term")
    func nextTermInMenu() {
        let menu = """
        <li> <a Style="font-size:18px;" href="/ChooseList/D01/D01">選課清單</a></li>
        <li> <a Style="font-size:18px;" href="/ChooseList/D03/D03">選課清單(1152)</a></li>
        <li> <a Style="font-size:18px;" href="/ChooseList/D02/D02">暑期選課清單</a></li>
        """
        #expect(CourseSelectionService.nextTerm(inListPage: menu) == "1152")
        #expect(CourseSelectionService.nextTerm(inListPage: #"<a href="/ChooseList/D01/D01">選課清單</a>"#) == nil)
    }

    @Test("the next term reads its own list, the term before it the first one, and another term neither")
    func listPageOfTerm() {
        #expect(CourseSelectionService.page(for: "1152", nextTerm: "1152") == .nextTerm)
        #expect(CourseSelectionService.page(for: "1151", nextTerm: "1152") == .termInSession)
        #expect(CourseSelectionService.page(for: "1152", nextTerm: nil) == .termInSession)
        #expect(CourseSelectionService.page(for: "1142", nextTerm: "1152") == nil)
    }

    @Test("an answer from the day-long cache is no live answer and keeps when the school gave it")
    func cachedAnswerIsNotLive() async throws {
        try await withExclusiveRealDefaults {
            let studentId = "T\(UUID().uuidString.prefix(8))"
            let semester = SemesterCatalog.selectionSemesterCode()
            let savedAt = Date()
            CourseSelectionService.saveEnrolledCoursesCache(studentId: studentId, semester: semester, courseNos: ["CS1001301"])
            defer { CourseSelectionService.invalidateEnrolledCoursesCache(for: studentId) }

            let answer = try await CourseSelectionService.fetchEnrolledCourseNos(
                session: .shared, studentId: studentId, password: "unused", for: testSignIn
            )
            let last = try #require(CourseSelectionService.lastAnswer(studentId: studentId, semester: semester))

            #expect(answer.courseNos == ["CS1001301"])
            #expect(!answer.live)
            #expect(last.courseNos == ["CS1001301"])
            #expect(abs(last.at.timeIntervalSince(savedAt)) < 5)
        }
    }
}
