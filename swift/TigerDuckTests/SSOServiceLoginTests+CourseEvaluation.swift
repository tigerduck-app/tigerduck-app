import Defaults
import Foundation
import Testing
@testable import TigerDuck

// In this suite because `SSOServerStub` is shared and the suite's tests reset it; serialized with
// them, the queued answers stay.
extension SSOServiceLoginTests {
    private struct FormBody: Decodable {
        let course_no: String
        let best: String
    }

    @Test("a failed sign-in of the evaluation leaves no English for every NTUST site")
    func evaluationSignInLeavesNoEnglishSiteCookie() async throws {
        SSOServerStub.reset()
        SSOServerStub.enqueue(.redirect(to: "/account/login?ReturnUrl=%2F"), for: URL.knownGood("https://ssoam2.ntust.edu.tw/"))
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

    private static func evaluationBodies() throws -> [String: FormBody] {
        let url = try #require(Bundle(for: SSOServerStub.self).url(forResource: "CourseEvaluationBodies", withExtension: "json"))
        return try JSONDecoder().decode([String: FormBody].self, from: Data(contentsOf: url))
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
        let courseNo = try #require(try evaluationBodies()["CourseEvaluationFormA.html"]).course_no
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

    @Test("a 5xx that looks like a sign-in page is the server's failure, and nothing signs in for it", arguments: [true, false])
    func evaluationServerFailureIsNoLapsedSession(isForm: Bool) async throws {
        SSOServerStub.reset()
        defer { SSOServerStub.reset() }
        let (_, list, course) = try Self.evaluationListWithFormA()
        let asked = isForm ? Self.evaluationFormURL : Self.evaluationListURL
        SSOServerStub.enqueue(.page(#"<form id="loginForm"></form>"#, status: 503), for: asked)

        await #expect(throws: SchoolServerError(status: 503)) {
            if isForm {
                _ = try await Self.evaluationSite().form(for: course, in: list)
            } else {
                _ = try await Self.evaluationSite().list(.final)
            }
        }
        #expect(SSOServerStub.requests.map(\.url) == [asked])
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

    /// The school with two courses left, which keeps what is posted and notes each request, and the
    /// backend that reads its captcha.
    private final class EvaluationSchool: @unchecked Sendable {
        static let (first, second) = ("CC9901101", "CS9902202")

        private let lock = NSLock()
        private let refusesCaptcha: Bool
        private let listFailsAfterPost: Bool
        private let listPage: String
        private let rejection: String
        private let forms: [String: String]
        private let answers: [String: String]
        private var left: Set<String> = [first, second]
        private var noted: [String] = []

        var steps: [String] { lock.withLock { noted } }

        @MainActor init(refusesCaptcha: Bool, listFailsAfterPost: Bool) throws {
            self.refusesCaptcha = refusesCaptcha
            self.listFailsAfterPost = listFailsAfterPost
            answers = Dictionary(uniqueKeysWithValues: try evaluationBodies().values.map { ($0.course_no, $0.best) })
            listPage = try evaluationPage("CourseEvaluationList")
            rejection = try evaluationPage("CourseEvaluationRejectCaptcha")
            forms = [
                Self.first: try evaluationPage("CourseEvaluationFormA"), Self.second: try evaluationPage("CourseEvaluationFormB"),
            ]
        }

        func currentList() -> String {
            listPage.replacing(#/<tr>.*?</tr>/#.dotMatchesNewlines()) { row in
                let html = String(row.output)
                if left.contains(where: html.contains) || !html.contains("checkbox") { return html }
                return html.replacing(#/<a .*?</a>/#.dotMatchesNewlines(), with: "")
                    .replacing(#"type="checkbox""#, with: #"checked="checked" type="checkbox""#)
            }
        }

        func answer(_ request: SSOServerStub.Request) -> SSOServerStub.Answer? {
            lock.withLock {
                let courseNo = request.body.firstMatch(of: #/(?:^|&)courseNo=([^&]*)/#).map { String($0.output.1) } ?? ""
                switch request.url.path {
                case CourseEvaluationTerm.final.listPath:
                    noted.append("list")
                    if listFailsAfterPost, noted.contains(where: { $0.hasPrefix("post") }) { return .failure(.timedOut) }
                    return .page(currentList())
                case CourseEvaluationTerm.final.formPath:
                    noted.append("form")
                    return forms[courseNo].map { .page($0) }
                case "/JudgeCourseServ/Captcha/GenerateCaptcha":
                    noted.append("captcha")
                    let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
                    return .init(status: 200, headers: ["Content-Type": "image/png"], body: "", rawBody: png)
                case "/v4/course-evaluations/captcha":
                    noted.append("read")
                    return .init(status: 200, headers: ["Content-Type": "application/json"], body: #"{"code": "1234"}"#)
                case CourseEvaluationTerm.final.submitPath:
                    let code = "&captcha=1234"
                    // The answers end with the comment, which a hand send fills in.
                    guard let best = answers[courseNo], request.body.hasPrefix(best.dropLast(code.count)),
                          request.body.hasSuffix(code) else { return nil }
                    noted.append("post \(courseNo)")
                    if refusesCaptcha { return .page(rejection.replacing(Self.second, with: courseNo)) }
                    left.remove(courseNo)
                    return .redirect(to: CourseEvaluationTerm.final.listPath)
                default:
                    return nil
                }
            }
        }
    }

    private static func withEvaluationSchool(
        refusesCaptcha: Bool = false, listFailsAfterPost: Bool = false,
        _ body: (CourseEvaluations, EvaluationSchool) async throws -> Void
    ) async throws {
        try await withExclusiveRealDefaults {
            let saved = (
                Defaults[.courseEvaluationCheck], Defaults[.courseEvaluationCheckAttemptedAt],
                Defaults[.courseEvaluationUnsureCourses], Defaults[.appLanguage]
            )
            Defaults[.appLanguage] = "zh-Hant"
            Defaults[.courseEvaluationUnsureCourses, for: testSignIn] = []
            defer {
                Defaults[.courseEvaluationCheck, for: testSignIn] = saved.0
                Defaults[.courseEvaluationCheckAttemptedAt, for: testSignIn] = saved.1
                Defaults[.courseEvaluationUnsureCourses, for: testSignIn] = saved.2
                Defaults[.appLanguage] = saved.3
                SSOServerStub.reset()
            }
            SSOServerStub.reset()
            let school = try EvaluationSchool(refusesCaptcha: refusesCaptcha, listFailsAfterPost: listFailsAfterPost)
            SSOServerStub.respond { school.answer($0) }
            try await body(await evaluations(showing: try CourseEvaluationList.parse(school.currentList(), term: .final)), school)
        }
    }

    private static func evaluations(showing list: CourseEvaluationList) async -> CourseEvaluations {
        let backend = BackendClient(
            baseURL: { URL.knownGood("https://backend.test/v4") }, session: SSOServerStub.session(),
            auth: BackendAuth(header: { ("Bearer A0", testSignIn) }, recover: { _, _, _ in false })
        )
        let owner = CourseEvaluations(captchaReader: CourseEvaluationCaptchaClient(backend: backend), claims: CourseEvaluationClaims())
        // Its sign-in finds no server, so the list is applied below.
        await owner.load(
            studentId: "B00000000", password: "not-a-password", signIn: testSignIn, session: SSOServerStub.session()
        )
        owner.apply(list)
        return owner
    }

    private static func states(in owner: CourseEvaluations) -> [CourseEvaluations.RowState] {
        [EvaluationSchool.first, EvaluationSchool.second].compactMap { courseNo in
            owner.list?.courses.first { $0.courseNo == courseNo }.map(owner.state)
        }
    }

    @Test("a batch posts each course once with one code, and reads the list before the first post and after each")
    func evaluationBatch() async throws {
        try await Self.withEvaluationSchool { owner, school in
            await owner.fillAll(.general)
            #expect(school.steps == [
                "list", "form", "form", "captcha", "read", "list", "post CC9901101", "list", "post CS9902202", "list",
            ])
            #expect(Self.states(in: owner) == [.done, .done])
            #expect(!owner.isBusy && owner.batchResult == nil && owner.unsure.isEmpty)
        }
    }

    @Test("a batch whose code is refused every time posts its first course three times and leaves both to the student")
    func evaluationBatchWithRefusedCodes() async throws {
        try await Self.withEvaluationSchool(refusesCaptcha: true) { owner, school in
            await owner.fillAll(.general)
            let round = ["captcha", "read", "list", "post CC9901101", "list", "list"]
            #expect(school.steps == ["list", "form", "form"] + round + round + round)
            #expect(Self.states(in: owner) == [.needsHand, .needsHand])
            #expect(!owner.isBusy && owner.batchResult?.sent == 0 && owner.unsure.isEmpty)
        }
    }

    @Test("a batch that cannot read the list after a post stops there, and no later batch posts that course again")
    func evaluationBatchWithoutTheListAfterAPost() async throws {
        try await Self.withEvaluationSchool(listFailsAfterPost: true) { owner, school in
            let listed = try #require(owner.list)
            await owner.fillAll(.general)
            let steps = ["list", "form", "form", "captcha", "read", "list", "post CC9901101", "list"]
            #expect(school.steps == steps)
            #expect(Self.states(in: owner) == [.needsHand, .needsHand])
            #expect(!owner.isBusy && owner.batchResult?.sent == 0 && owner.unsure == [EvaluationSchool.first])
            await owner.fillAll(.general)
            #expect(school.steps == steps)

            let reopened = await Self.evaluations(showing: listed)
            #expect(Self.states(in: reopened) == [.needsHand, .pending])
            await reopened.fillAll(.general)
            #expect(school.steps == steps + ["list"])
        }
    }

    private static func handSend(in owner: CourseEvaluations) async throws -> (draft: CourseEvaluationDraft, closes: Bool) {
        let course = try #require(owner.list?.courses.first { $0.courseNo == EvaluationSchool.first })
        let draft = CourseEvaluationDraft(course: course, in: owner)
        await draft.load()
        draft.fillBest()
        return (draft, await draft.send())
    }

    @Test("a hand send posts once: accepted it is done, a refused code asks for a new one, and no list after it leaves it to the student")
    func evaluationHandSend() async throws {
        let sent = ["form", "list", "captcha", "read", "post CC9901101", "list"]
        try await Self.withEvaluationSchool { owner, school in
            let closes = try await Self.handSend(in: owner).closes
            #expect(closes)
            #expect(school.steps == sent)
            #expect(Self.states(in: owner) == [.done, .pending] && !owner.isBusy)
        }
        try await Self.withEvaluationSchool(refusesCaptcha: true) { owner, school in
            let (draft, closes) = try await Self.handSend(in: owner)
            #expect(!closes && draft.captchaImage != nil)
            #expect(school.steps == sent + ["list", "captcha"])
            #expect(Self.states(in: owner) == [.pending, .pending] && !owner.isBusy)
        }
        try await Self.withEvaluationSchool(listFailsAfterPost: true) { owner, school in
            let closes = try await Self.handSend(in: owner).closes
            #expect(closes)
            #expect(school.steps == sent)
            #expect(Self.states(in: owner) == [.needsHand, .pending] && !owner.isBusy)
            #expect(owner.unsure == [EvaluationSchool.first])
        }
    }
}
