import Foundation
import Testing
@testable import TigerDuck

// In this suite because `SSOServerStub` is shared and the suite's tests reset it; serialized with
// them, the queued answers stay.
extension SSOServiceLoginTests {
    private static let termInSessionList = URL.knownGood("https://courseselection.ntust.edu.tw/ChooseList/D01/D01")
    private static let nextTermList = URL.knownGood("https://courseselection.ntust.edu.tw/ChooseList/D03/D03")

    private static func listPage(nextTerm: String, courseNo: String, note: String = "") -> String {
        """
        <html><body>
        <a href="/ChooseList/D01/D01">選課清單</a>
        <a href="/ChooseList/D03/D03">選課清單\(nextTerm.isEmpty ? "" : "(\(nextTerm))")</a>
        <table><tr><td>\(courseNo)</td><td>課程</td><td>\(note)</td></tr></table>
        <table><tr><td>1</td><td>08:10～09:00</td><td>課程<br>\(courseNo.suffix(3))<br></td>\(String(repeating: "<td></td>", count: 6))</tr></table>
        </body></html>
        """
    }

    @Test("the open term's courses come from its own list once the first list keeps the term in session")
    func nextTermCoursesComeFromItsList() async throws {
        try await withExclusiveRealDefaults {
            let studentId = "T\(UUID().uuidString.prefix(8))"
            defer { CourseSelectionService.invalidateEnrolledCoursesCache(for: studentId) }
            let semester = SemesterCatalog.selectionSemesterCode()
            SSOServerStub.reset()
            SSOServerStub.enqueue(.redirect(to: "/Home/Index"), for: Self.probeURL)
            SSOServerStub.enqueue(.page(Self.listPage(nextTerm: semester, courseNo: "CS3009301")), for: Self.termInSessionList)
            SSOServerStub.enqueue(.page(Self.listPage(nextTerm: semester, courseNo: "CS3010301")), for: Self.nextTermList)

            let answer = try await CourseSelectionService.fetchEnrolledCourseNos(
                session: SSOServerStub.session(), studentId: studentId, password: "unused", forceRefresh: true,
                for: testSignIn
            )

            #expect(answer.courseNos == ["CS3010301"])
            #expect(answer.live)
            #expect(CourseSelectionService.lastRooms(studentId: studentId, semester: semester)
                == ListedRooms(byCourse: ["CS3010301": ["1-1": "301"]], isFresh: true))
            #expect(posts.isEmpty)
        }
    }

    @Test("a list whose every course is withdrawn from names them, and the answer kept from before it is forgotten")
    func everyCourseWithdrawn() async throws {
        try await withExclusiveRealDefaults {
            let studentId = "T\(UUID().uuidString.prefix(8))"
            defer { CourseSelectionService.invalidateEnrolledCoursesCache(for: studentId) }
            let semester = SemesterCatalog.selectionSemesterCode()
            CourseSelectionService.saveEnrolledCoursesCache(studentId: studentId, semester: semester, courseNos: ["CS3010301"])
            SSOServerStub.reset()
            SSOServerStub.enqueue(.redirect(to: "/Home/Index"), for: Self.probeURL)
            SSOServerStub.enqueue(.page(Self.listPage(nextTerm: semester, courseNo: "CS3009301")), for: Self.termInSessionList)
            SSOServerStub.enqueue(
                .page(Self.listPage(nextTerm: semester, courseNo: "CS3010301", note: "二次退選")), for: Self.nextTermList
            )

            let answer = try await CourseSelectionService.fetchEnrolledCourseNos(
                session: SSOServerStub.session(), studentId: studentId, password: "unused", forceRefresh: true,
                for: testSignIn
            )

            #expect(answer.courseNos.isEmpty)
            #expect(answer.withdrawn == ["CS3010301"])
            #expect(CourseSelectionService.lastAnswer(studentId: studentId, semester: semester) == nil)
        }
    }

    @Test("a list the site answers with the other list gives no answer", arguments: [termInSessionList, nextTermList])
    func aListAnsweredWithTheOther(asked: URL) async throws {
        try await withExclusiveRealDefaults {
            let studentId = "T\(UUID().uuidString.prefix(8))"
            defer { CourseSelectionService.invalidateEnrolledCoursesCache(for: studentId) }
            let semester = SemesterCatalog.selectionSemesterCode()
            let other = asked == Self.nextTermList ? Self.termInSessionList : Self.nextTermList
            SSOServerStub.reset()
            SSOServerStub.enqueue(.redirect(to: "/Home/Index"), for: Self.probeURL)
            for _ in 0..<2 {
                SSOServerStub.enqueue(.page(Self.listPage(nextTerm: semester, courseNo: "CS3009301")), for: other)
            }
            SSOServerStub.enqueue(.follow(to: other), for: asked)

            await #expect(throws: CourseServiceError.self) {
                _ = try await CourseSelectionService.fetchEnrolledCourseNos(
                    session: SSOServerStub.session(), studentId: studentId, password: "unused", forceRefresh: true,
                    for: testSignIn
                )
            }

            #expect(CourseSelectionService.lastAnswer(studentId: studentId, semester: semester) == nil)
            #expect(posts.isEmpty)
        }
    }

    @Test("a list or a sign-in page the school fails to serve posts no password and is no answer",
          arguments: [true, false])
    func aServerFailure(isSignedIn: Bool) async throws {
        try await withExclusiveRealDefaults {
            let studentId = "T\(UUID().uuidString.prefix(8))"
            defer { CourseSelectionService.invalidateEnrolledCoursesCache(for: studentId) }
            SSOServerStub.reset()
            SSOServerStub.enqueue(isSignedIn ? .redirect(to: "/Home/Index") : .page("", status: 503), for: Self.probeURL)
            let failing = isSignedIn ? Self.termInSessionList : CourseSelectionService.courseSelectionRoot
            SSOServerStub.enqueue(.page(#"<form id="loginForm"></form>"#, status: 503), for: failing)

            await #expect(throws: SchoolServerError(status: 503)) {
                _ = try await CourseSelectionService.fetchEnrolledCourseNos(
                    session: SSOServerStub.session(), studentId: studentId, password: "unused", forceRefresh: true,
                    for: testSignIn
                )
            }

            #expect(posts.isEmpty)
        }
    }

    @Test("a second list whose term the menu leaves out gives no answer, and a term neither list serves no courses",
          arguments: [("", false), ("0992", true)])
    func unreadOrUnservedTermReadsNoList(nextTerm: String, answers: Bool) async throws {
        try await withExclusiveRealDefaults {
            let studentId = "T\(UUID().uuidString.prefix(8))"
            defer { CourseSelectionService.invalidateEnrolledCoursesCache(for: studentId) }
            SSOServerStub.reset()
            SSOServerStub.enqueue(.redirect(to: "/Home/Index"), for: Self.probeURL)
            SSOServerStub.enqueue(.page(Self.listPage(nextTerm: nextTerm, courseNo: "CS3009301")), for: Self.termInSessionList)

            let answer = try? await CourseSelectionService.fetchEnrolledCourseNos(
                session: SSOServerStub.session(), studentId: studentId, password: "unused", forceRefresh: true,
                for: testSignIn
            )

            if answers {
                #expect(answer?.courseNos == [] && answer?.live == false)
            } else {
                #expect(answer == nil)
            }
            #expect(!SSOServerStub.requests.contains { $0.url == Self.nextTermList })
        }
    }
}
