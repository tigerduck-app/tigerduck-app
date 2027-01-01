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

    private static func timetable(_ cells: [String: String]) -> String {
        let days = ["一", "二", "三", "四", "五", "六", "日"]
        let rows = ["1", "2", "A"].map { period in
            let slots = (1...7).map { "<td align=\"center\">\(cells["\($0)-\(period)"] ?? "")</td>" }
            return "<tr><td> \(period) </td><td>08:10～<br />09:00</td>\(slots.joined())</tr>"
        }
        return """
        <table><tr><td>節次</td><td>時間</td>\(days.map { "<td>星期\($0)</td>" }.joined())</tr>
        \(rows.joined(separator: "\n"))
        </table>
        """
    }

    private static func cell(_ name: String, _ room: String, warning: String = "") -> String {
        "\(name)<br>\(room)<br> <span style=\"background-color:Red;color:white\">\(warning)</span> <br> "
    }

    @Test("the timetable under the list gives a room for each period, with none for a course without one, of a name two courses share or not in the list")
    func roomsInTheTimetable() {
        let html = """
        <table><tr><td>課碼</td><td>課程名稱</td></tr>
        <tr><td>CS1010001 </td><td> 程式設計 &amp; 實作</td></tr><tr><td>MA1010002</td><td>微積分</td></tr>
        <tr><td>PE1010003</td><td>排球</td></tr><tr><td>GE1010004</td><td>專題</td></tr><tr><td>GE1010005</td><td>專題</td></tr>
        </table>
        """ + Self.timetable([
            "1-1": Self.cell("程式設計 &amp; 實作", "TR-313"), "1-2": Self.cell("程式設計 &amp; 實作", "TR-313", warning: "衝堂"),
            "3-A": Self.cell("程式設計 &amp; 實作", " TR-409-2 "), "2-1": Self.cell("微積分", "IB-101"),
            "2-2": "微積分</br>IB-103<BR>", "4-1": Self.cell("排球", ""), "5-1": Self.cell("專題", "TR-101"), "5-2": Self.cell("別的課", "TR-102"),
            "7-2": Self.cell("微積分", "IB-102") + Self.cell("程式設計 &amp; 實作", "TR-314"),
        ])

        #expect(CourseListTimetable.rooms(in: html) == [
            "CS1010001": ["1-1": "TR-313", "1-2": "TR-313", "3-A": "TR-409-2", "7-2": "TR-314"],
            "MA1010002": ["2-1": "IB-101", "2-2": "IB-103", "7-2": "IB-102"],
        ])
        #expect(CourseSelectionService.courses(inListPage: html).enrolled.count == 5)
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

    @Test("the menu links the lists there are, and names one by the term in its label")
    func listsInTheMenu() {
        let menu = """
        <li> <a Style="font-size:18px;" href="/ChooseList/D01/D01">選課清單</a></li>
        <li> <a Style="font-size:18px;" href="/ChooseList/D03/D03">選課清單(1152)</a></li>
        <li> <a Style="font-size:18px;" href="/ChooseList/D02/D02">暑期選課清單</a></li>
        """
        #expect(CourseSelectionService.linkedLists(inListPage: menu) == [.termInSession: nil, .nextTerm: "1152", .summer: nil])
        #expect(CourseSelectionService.linkedLists(inListPage: #"<a href="/ChooseList/D01/D01">選課清單</a><a href="/Add/D03/D03">加選(1152)</a>"#) == [.termInSession: nil])
        #expect(CourseSelectionService.linkedLists(inListPage: "").isEmpty)
    }

    @Test("the next term reads its own list, the term before it the first one, and another term neither")
    func listPageOfTerm() {
        let linked: [CourseSelectionService.ListPage: String?] = [.termInSession: nil, .summer: nil, .nextTerm: "1152"]
        #expect(CourseSelectionService.page(for: "1152", linked: linked) == .nextTerm)
        #expect(CourseSelectionService.page(for: "1151", linked: linked) == .termInSession)
        #expect(CourseSelectionService.page(for: "1152", linked: [.termInSession: nil]) == .termInSession)
        #expect(CourseSelectionService.page(for: "1142", linked: linked) == nil)
    }

    @Test("a summer term reads the summer list, unless the menu names it for another summer or has none beside the next term's")
    func listPageOfASummerTerm() {
        #expect(CourseSelectionService.page(for: "115H", linked: [.termInSession: nil, .summer: nil]) == .summer)
        #expect(CourseSelectionService.page(for: "115H", linked: [.termInSession: nil, .summer: "115H", .nextTerm: "1161"]) == .summer)
        #expect(CourseSelectionService.page(for: "115H", linked: [.termInSession: nil, .summer: "114H", .nextTerm: "1161"]) == nil)
        #expect(CourseSelectionService.page(for: "115H", linked: [.termInSession: nil, .nextTerm: "1161"]) == nil)
        #expect(CourseSelectionService.page(for: "115H", linked: [.termInSession: nil]) == .termInSession)
        #expect(CourseSelectionService.page(for: "115H", linked: [.termInSession: "1152"]) == nil)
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

    @Test("a list 4.2.16 kept, which has no rooms, is still read, and its rooms are old after a day", arguments: [(1.0, true), (25.0, false)])
    func listKeptWithoutRooms(hours: Double, isFresh: Bool) async throws {
        try await withExclusiveRealDefaults {
            let studentId = "T\(UUID().uuidString.prefix(8))"
            let key = "enrolledCourseNosCache"
            let kept = AppUserDefaults.standard.data(forKey: key)
            defer { AppUserDefaults.standard.set(kept, forKey: key) }
            let cachedAt = Date().timeIntervalSince1970 - hours * 3600
            let list = #"{"\#(studentId):1152":{"courseNos":["CS1001301"],"cachedAt":\#(cachedAt)}}"#
            AppUserDefaults.standard.set(Data(list.utf8), forKey: key)

            let answer = CourseSelectionService.lastAnswer(studentId: studentId, semester: "1152")
            #expect(answer?.courseNos == (isFresh ? ["CS1001301"] : nil))
            #expect(CourseSelectionService.lastRooms(studentId: studentId, semester: "1152") == ListedRooms(isFresh: isFresh))
        }
    }
}
