import Defaults
import Foundation
import Testing
@testable import TigerDuck

// In this suite because `SSOServerStub` is shared and the suite's tests reset it; serialized with
// them, the queued answers stay.
extension SSOServiceLoginTests {
    private struct FormBody: Decodable {
        let course_no: String
    }

    @Test("a failed sign-in of the evaluation leaves no English for every NTUST site")
    func evaluationSignInLeavesNoEnglishSiteCookie() async throws {
        SSOServerStub.reset()
        SSOServerStub.enqueue(.failure(.cannotConnectToHost), for: URL.knownGood("https://ssoam2.ntust.edu.tw/"))
        SSOServerStub.enqueue(.failure(.cannotConnectToHost), for: CourseEvaluationSite.entryURL)
        let session = SSOServerStub.session()
        let jar = try #require(session.configuration.httpCookieStorage)
        jar.setCookie(try #require(HTTPCookie(properties: [
            .name: "ntustLan", .value: "en-US", .domain: ".ntust.edu.tw", .path: "/",
        ])))
        let site = CourseEvaluationSite(
            session: session, studentId: "B00000000", password: "not-a-password", signIn: testSignIn, english: true
        )
        await #expect(throws: (any Error).self) { try await site.openList() }
        #expect(jar.cookies?.contains { $0.name == "ntustLan" } == false)
        #expect(posts.isEmpty)
    }

    private static func evaluationPage(_ name: String) throws -> String {
        let url = try #require(Bundle(for: SSOServerStub.self).url(forResource: name, withExtension: "html"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    private static func evaluationSite() -> CourseEvaluationSite {
        CourseEvaluationSite(
            session: SSOServerStub.session(), studentId: "B00000000", password: "not-a-password", signIn: testSignIn, english: false
        )
    }

    private static let evaluationListURL = URL(string: CourseEvaluationTerm.origin + CourseEvaluationTerm.final.listPath)!
    private static let evaluationFormURL = URL(string: CourseEvaluationTerm.origin + CourseEvaluationTerm.final.formPath)!

    private static func evaluationListWithFormA() throws -> (page: String, list: CourseEvaluationList, course: CourseEvaluationCourse) {
        let page = try evaluationPage("CourseEvaluationList")
        let list = try CourseEvaluationList.parse(page, term: .final)
        let bodies = try #require(Bundle(for: SSOServerStub.self).url(forResource: "CourseEvaluationBodies", withExtension: "json"))
        let courseNo = try #require(
            try JSONDecoder().decode([String: FormBody].self, from: Data(contentsOf: bodies))["CourseEvaluationFormA.html"]
        ).course_no
        return (page, list, try #require(list.courses.first { $0.courseNo == courseNo }))
    }

    @Test("a form the school asked to sign in for again is opened with the token of the list read after it")
    func evaluationFormTakesTheNewListsToken() async throws {
        SSOServerStub.reset()
        defer { SSOServerStub.reset() }
        let (page, list, course) = try Self.evaluationListWithFormA()
        let (listURL, formURL) = (Self.evaluationListURL, Self.evaluationFormURL)
        SSOServerStub.enqueue(.page("", status: 400), for: formURL)
        SSOServerStub.enqueue(.page(page.replacingOccurrences(of: list.token, with: "RENEWED")), for: listURL)
        SSOServerStub.enqueue(.page(try Self.evaluationPage("CourseEvaluationFormA")), for: formURL)

        let form = try await Self.evaluationSite().form(for: course, in: list)
        #expect(form.courseNo == course.courseNo)
        #expect(posts.map { $0.body.contains("__RequestVerificationToken=RENEWED") } == [false, true])
    }

    @Test("a form whose captcha never comes says so, posts nothing and keeps its answers for another Send")
    func evaluationWithoutACaptchaImage() async throws {
        let (listPage, list, course) = try Self.evaluationListWithFormA()
        let (listURL, formURL) = (Self.evaluationListURL, Self.evaluationFormURL)
        let formPage = try Self.evaluationPage("CourseEvaluationFormA")

        try await withExclusiveRealDefaults {
            let saved = (
                Defaults[.courseEvaluationCheck], Defaults[.courseEvaluationCheckAttemptedAt], Defaults[.appLanguage]
            )
            Defaults[.appLanguage] = "zh-Hant"
            defer {
                Defaults[.courseEvaluationCheck, for: testSignIn] = saved.0
                Defaults[.courseEvaluationCheckAttemptedAt, for: testSignIn] = saved.1
                Defaults[.appLanguage] = saved.2
                SSOServerStub.reset()
            }
            SSOServerStub.reset()
            let owner = CourseEvaluations(claims: CourseEvaluationClaims())
            // Its sign-in finds no server, so the list is applied below.
            await owner.load(
                studentId: "B00000000", password: "not-a-password", signIn: testSignIn, session: SSOServerStub.session()
            )
            owner.apply(list)
            SSOServerStub.enqueue(.page(formPage), for: formURL)
            SSOServerStub.enqueue(.page(listPage), for: listURL)
            let draft = CourseEvaluationDraft(course: course, in: owner)
            await draft.load()
            draft.fillBest()
            let answers = draft.answers

            #expect(await draft.send() == false)
            #expect(draft.sendFailure != nil)
            #expect(draft.answers == answers && draft.captchaImage == nil && draft.canSend && !owner.isBusy)
            #expect(posts.map(\.url) == [formURL])
        }
    }

    @Test("a list read and a post's list each count as an attempt and keep their result for the red dot")
    func courseEvaluationReadsAreRecorded() async throws {
        try await withExclusiveRealDefaults {
            let saved = (
                Defaults[.courseEvaluationCheck], Defaults[.courseEvaluationCheckAttemptedAt],
                Defaults[.courseEvaluationUnsureCourses]
            )
            defer {
                Defaults[.courseEvaluationCheck, for: testSignIn] = saved.0
                Defaults[.courseEvaluationCheckAttemptedAt, for: testSignIn] = saved.1
                Defaults[.courseEvaluationUnsureCourses, for: testSignIn] = saved.2
                SSOServerStub.reset()
            }
            SSOServerStub.reset()
            let bundle = Bundle(for: SSOServerStub.self)
            func fixture(_ name: String, _ type: String) throws -> Data {
                try Data(contentsOf: try #require(bundle.url(forResource: name, withExtension: type)))
            }
            let listPage = try #require(String(data: try fixture("CourseEvaluationList", "html"), encoding: .utf8))
            let list = try CourseEvaluationList.parse(listPage, term: .final)
            let formCourse = try JSONDecoder().decode([String: FormBody].self, from: try fixture("CourseEvaluationBodies", "json"))
            let courseNo = try #require(formCourse["CourseEvaluationFormA.html"]).course_no
            let course = try #require(list.courses.first { $0.courseNo == courseNo })
            let formPage = try #require(String(data: try fixture("CourseEvaluationFormA", "html"), encoding: .utf8))
            let form = try CourseEvaluationForm.parse(formPage, term: .final, course: course)
            let listURL = URL(string: CourseEvaluationTerm.origin + CourseEvaluationTerm.final.listPath)!
            let submitURL = URL(string: CourseEvaluationTerm.origin + CourseEvaluationTerm.final.submitPath)!
            let site = CourseEvaluationSite(
                session: SSOServerStub.session(), studentId: "B00000000", password: "not-a-password", signIn: testSignIn,
                english: false
            )
            let pending = list.courses.filter { !$0.isDone }.count
            func storeOldResult() {
                Defaults[.courseEvaluationCheck, for: testSignIn] = CourseEvaluationCheck(nil, readStartedAt: .distantPast)
                Defaults[.courseEvaluationCheckAttemptedAt, for: testSignIn] = nil
            }

            storeOldResult()
            SSOServerStub.enqueue(.page(listPage), for: listURL)
            _ = try await CourseEvaluationReminder.list(.final, on: site)
            #expect(Defaults[.courseEvaluationCheck]?.outcome == .pending(pending))
            #expect(Defaults[.courseEvaluationCheckAttemptedAt] != nil)

            storeOldResult()
            SSOServerStub.enqueue(.redirect(to: CourseEvaluationTerm.final.listPath), for: submitURL)
            SSOServerStub.enqueue(.page(listPage), for: listURL)
            let answer = await CourseEvaluationReminder.submit("x=1", of: form, before: list, on: site)
            #expect(answer.list != nil)
            #expect(Defaults[.courseEvaluationCheck]?.outcome == .pending(pending))
            #expect(Defaults[.courseEvaluationCheckAttemptedAt] != nil)
        }
    }
}
