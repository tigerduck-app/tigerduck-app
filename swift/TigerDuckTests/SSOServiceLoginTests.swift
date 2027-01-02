import Defaults
import Foundation
import os
import Testing
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct SSOServiceLoginTests {
    typealias Pages = SSOPageFixtures

    static let probeURL = URL(string: "https://ssoam2.ntust.edu.tw/")!
    static let loginURL = URL(
        string: "https://ssoam2.ntust.edu.tw/account/login?ReturnUrl=%2Fconnect%2Fauthorize%3Fclient_id%3Dstub"
    )!
    static let postURL = URL(
        string: "https://ssoam2.ntust.edu.tw/account/login?ReturnUrl=%2Fconnect%2Fauthorize%2Fcallback"
    )!
    static let servicePage = "<html><body><table><tr><td>CS1001301</td></tr></table></body></html>"
    nonisolated static let now = Date(timeIntervalSince1970: 1_500_000)
    private static let notSignedIn = SSOServerStub.Answer.redirect(to: "/account/login?ReturnUrl=%2F")

    static func serviceURL() -> URL {
        URL(string: "https://service.stub.invalid/\(UUID().uuidString)/")!
    }

    static func enqueueSignInForm(for service: URL) {
        SSOServerStub.enqueue(.follow(to: loginURL), for: service)
        SSOServerStub.enqueue(.page(Pages.ssoam2Login), for: loginURL)
    }

    struct Outcome {
        let result: Result<Bool, Error>
        let refusals: (count: Int, last: Date?)
        let wrongPassword: Bool
    }

    func withRefusals<T>(
        _ count: Int, last: Date? = nil, wrongPassword: Bool = false, _ body: () async -> T
    ) async -> T {
        await withExclusiveRealDefaults {
            let saved = (
                SchoolPasswordPosts.storedPasswordRefusals, Defaults[.ssoLoginTimestamp], SchoolPasswordPosts.storedPasswordIsWrong
            )
            SchoolPasswordPosts.setStoredPasswordRefusals((count, last), wrongPassword: wrongPassword, for: testSignIn)
            defer {
                SchoolPasswordPosts.setStoredPasswordRefusals(saved.0, wrongPassword: saved.2, for: testSignIn)
                Defaults[.ssoLoginTimestamp, for: testSignIn] = saved.1
            }
            return await body()
        }
    }

    func signIn(
        _ serviceURL: URL,
        interactive: Bool = false,
        postsPassword: Bool = true,
        refusals: Int = 0,
        lastRefusal: Date = SSOServiceLoginTests.now,
        wrongPassword: Bool = false,
        session: URLSession = SSOServerStub.session(),
        for account: SignIn = testSignIn,
        setUp: () -> Void
    ) async -> Outcome {
        SSOServerStub.reset()
        setUp()
        return await withRefusals(refusals, last: refusals > 0 ? lastRefusal : nil, wrongPassword: wrongPassword) {
            let result: Result<Bool, Error>
            do {
                result = .success(try await SSOLoginService.ensureServiceLogin(
                    session: session,
                    serviceURL: serviceURL,
                    studentId: "B00000000",
                    password: "unused", for: account,
                    interactive: interactive, postsPassword: postsPassword,
                    now: { Self.now }
                ))
            } catch {
                result = .failure(error)
            }
            return Outcome(
                result: result, refusals: SchoolPasswordPosts.storedPasswordRefusals,
                wrongPassword: SchoolPasswordPosts.storedPasswordIsWrong
            )
        }
    }

    var posts: [SSOServerStub.Request] {
        SSOServerStub.requests.filter { $0.method == "POST" }
    }

    @Test("a service that answers 503 is not asked twice, and its page is not a sign-in")
    func serverFailureIsNoSignIn() async {
        let service = Self.serviceURL()
        let outcome = await signIn(service) {
            SSOServerStub.enqueue(.page(Pages.maintenance, status: 503), for: service)
        }
        guard case .failure(is SchoolServerError) = outcome.result else {
            Issue.record("expected the server's failure, got \(outcome.result)")
            return
        }
        #expect(posts.isEmpty)
        #expect(SSOServerStub.requests.map(\.url) == [service])
        #expect(outcome.refusals.count == 0)
    }

    private static let bridgeURL = URL(string: "https://service.ntust.edu.tw/signin-oidc")!
    private static let bridgePage = """
        <html><body><form method="post" action="\(bridgeURL.absoluteString)">
        <input type="hidden" name="code" value="stub-code"><input type="hidden" name="state" value="stub">
        <input type="hidden" name="iss" value="https://ssoam2.ntust.edu.tw">
        </form></body></html>
        """

    @Test("a service that answers a live session's hand-over with 503 gets no password")
    func serverFailureAfterTheHandOverIsNoSignIn() async {
        let service = Self.serviceURL()
        let outcome = await signIn(service) {
            SSOServerStub.enqueue(.page(Self.bridgePage), for: service)
            SSOServerStub.enqueue(.page(Pages.ssoam2Login, status: 503), for: Self.bridgeURL)
        }
        guard case .failure(is SchoolServerError) = outcome.result else {
            Issue.record("expected the server's failure, got \(outcome.result)")
            return
        }
        #expect(SSOServerStub.requests.map(\.url) == [service, Self.bridgeURL])
    }

    @Test("a password the school accepted is a sign-in although the service answers the hand-over with 503")
    func serverFailureAfterThePasswordIsASignIn() async {
        let service = Self.serviceURL()
        let outcome = await signIn(service, interactive: true) {
            Self.enqueueSignInForm(for: service)
            Self.enqueueSignInForm(for: service)
            SSOServerStub.enqueue(.page(Self.bridgePage), for: Self.postURL)
            SSOServerStub.enqueue(.page(Pages.maintenance, status: 503), for: Self.bridgeURL)
            SSOServerStub.enqueue(.redirect(to: "/Home/Index"), for: Self.probeURL)
        }
        guard case .success(true) = outcome.result else {
            Issue.record("expected a sign-in, got \(outcome.result)")
            return
        }
        #expect(posts.map(\.url) == [Self.postURL, Self.bridgeURL])
    }

    @Test("a maintenance page without a live SSO session is not a sign-in")
    func maintenancePageIsNoSignIn() async {
        let service = Self.serviceURL()
        let outcome = await signIn(service) {
            SSOServerStub.enqueue(.page(Pages.maintenance), for: service)
            SSOServerStub.enqueue(.page(Pages.maintenance), for: service)
            SSOServerStub.enqueue(Self.notSignedIn, for: Self.probeURL)
            SSOServerStub.enqueue(Self.notSignedIn, for: Self.probeURL)
        }
        guard case .failure(SSOLoginError.loginFormNotFound) = outcome.result else {
            Issue.record("expected loginFormNotFound, got \(outcome.result)")
            return
        }
        #expect(posts.isEmpty)
        #expect(SSOServerStub.requests.filter { $0.url == service }.count == 2)
        #expect(outcome.refusals.count == 0)
    }

    @Test("ssoam's NetIQ form asks for a browser sign-in")
    func netIQFormNeedsABrowser() async {
        let service = Self.serviceURL()
        let outcome = await signIn(service) {
            SSOServerStub.enqueue(.follow(to: Pages.netIQLoginURL), for: service)
            SSOServerStub.enqueue(.page(Pages.netIQLogin), for: Pages.netIQLoginURL)
        }
        guard case .failure(SSOLoginError.interactiveLoginRequired) = outcome.result else {
            Issue.record("expected interactiveLoginRequired, got \(outcome.result)")
            return
        }
        #expect(SSOServerStub.requests.map(\.url) == [service, Pages.netIQLoginURL])
    }

    @Test("a service page with a live SSO session signs in without posting")
    func liveSessionSignsIn() async {
        let service = Self.serviceURL()
        let outcome = await signIn(service) {
            SSOServerStub.enqueue(.page(Self.servicePage), for: service)
            SSOServerStub.enqueue(.redirect(to: "/Home/Index"), for: Self.probeURL)
        }
        guard case .success(true) = outcome.result else {
            Issue.record("expected a sign-in, got \(outcome.result)")
            return
        }
        #expect(posts.isEmpty)
    }

    @Test("a sign-in that may not post the password goes no further than a service page that is signed out")
    func neverPosts() async {
        let service = Self.serviceURL()
        let outcome = await signIn(service, postsPassword: false) {
            Self.enqueueSignInForm(for: service)
            Self.enqueueSignInForm(for: service)
            SSOServerStub.enqueue(.page(Self.servicePage), for: Self.postURL)
        }
        guard case .failure(SSOLoginError.interactiveLoginRequired) = outcome.result else {
            Issue.record("expected no sign-in, got \(outcome.result)")
            return
        }
        #expect(posts.isEmpty)
        #expect(outcome.refusals.count == 0)
    }

    /// The session may be the stored account's, but the password is the one just typed, which the
    /// school checks only on the form (https://github.com/tigerduck-app/tigerduck-app/issues/412).
    @Test("a sign-in the user starts on a live session still posts the typed password")
    func interactiveSignInOnALiveSessionPostsThePassword() async {
        let service = Self.serviceURL()
        let outcome = await signIn(service, interactive: true) {
            SSOServerStub.enqueue(.page(Self.servicePage), for: service)
            Self.enqueueSignInForm(for: service)
            SSOServerStub.enqueue(.page(Self.servicePage), for: Self.postURL)
            SSOServerStub.enqueue(.redirect(to: "/Home/Index"), for: Self.probeURL)
        }
        guard case .success(true) = outcome.result else {
            Issue.record("expected a sign-in, got \(outcome.result)")
            return
        }
        #expect(posts.map(\.url) == [Self.postURL])
        #expect(posts.first?.body.contains("Password=unused") == true)
    }

    @Test("a sign-in the user starts at ssoam2 itself opens its page once and posts the password there")
    func signInAtTheSSOItself() async {
        let page = SchoolSignIn.ssoSignInPage
        let outcome = await signIn(page, interactive: true) {
            SSOServerStub.enqueue(.page(Pages.ssoam2Login), for: page)
            SSOServerStub.enqueue(.page(Self.servicePage), for: Self.postURL)
            SSOServerStub.enqueue(.redirect(to: "/Home/Index"), for: Self.probeURL)
        }
        guard case .success(true) = outcome.result else {
            Issue.record("expected a sign-in, got \(outcome.result)")
            return
        }
        #expect(SSOServerStub.requests.map(\.url) == [page, Self.postURL, Self.probeURL])
    }

    @Test("a silent renewal at ssoam2 itself posts nothing while the session lives")
    func renewalAtTheSSOItselfFindsTheSession() async {
        let page = SchoolSignIn.ssoSignInPage
        let outcome = await signIn(page) {
            SSOServerStub.enqueue(.redirect(to: "/Home/Index"), for: page)
            SSOServerStub.enqueue(.redirect(to: "/Home/Index"), for: page)
        }
        guard case .success(true) = outcome.result else {
            Issue.record("expected a live session, got \(outcome.result)")
            return
        }
        #expect(posts.isEmpty)
    }

    @Test("a mistyped password in a sign-in the user starts on a live session is refused")
    func interactiveSignInOnALiveSessionRefusesAMistypedPassword() async {
        let service = Self.serviceURL()
        let outcome = await signIn(service, interactive: true) {
            SSOServerStub.enqueue(.page(Self.servicePage), for: service)
            SSOServerStub.enqueue(.redirect(to: "/Home/Index"), for: Self.probeURL)
            Self.enqueueSignInForm(for: service)
            SSOServerStub.enqueue(.page(Pages.ssoam2LoginRejected), for: Self.postURL)
        }
        guard case .failure(SSOLoginError.loginFailed) = outcome.result else {
            Issue.record("expected loginFailed, got \(outcome.result)")
            return
        }
        #expect(posts.count == 1)
        #expect(outcome.refusals.count == 0)
    }

    @Test("a visit sent to the campus portal reaches the sign-in form once the service's cookies are gone")
    func portalVisitSignsInThroughTheForm() async {
        let service = Self.serviceURL()
        let portal = "<html><body><h1>臺科大校園入口</h1><a href=\"/login\">登入</a></body></html>"
        let outcome = await signIn(service) {
            SSOServerStub.enqueue(.page(portal), for: service)
            SSOServerStub.enqueue(Self.notSignedIn, for: Self.probeURL)
            Self.enqueueSignInForm(for: service)
            Self.enqueueSignInForm(for: service)
            SSOServerStub.enqueue(.page(Self.servicePage), for: Self.postURL)
            SSOServerStub.enqueue(.redirect(to: "/Home/Index"), for: Self.probeURL)
        }
        guard case .success(true) = outcome.result else {
            Issue.record("expected a sign-in, got \(outcome.result)")
            return
        }
        #expect(posts.map(\.url) == [Self.postURL])
        #expect(posts.first?.body.contains("Username=B00000000") == true)
    }

    @Test("a password POST answered with an error page and no live session is not a sign-in")
    func errorPageAfterThePostIsNoSignIn() async {
        let service = Self.serviceURL()
        let outcome = await signIn(service, interactive: true) {
            Self.enqueueSignInForm(for: service)
            Self.enqueueSignInForm(for: service)
            SSOServerStub.enqueue(.page(Pages.maintenance, status: 500), for: Self.postURL)
            SSOServerStub.enqueue(Self.notSignedIn, for: Self.probeURL)
        }
        guard case .failure(SSOLoginError.invalidResponse) = outcome.result else {
            Issue.record("expected invalidResponse, got \(outcome.result)")
            return
        }
        #expect(outcome.refusals.count == 0)
    }

    @Test("a sign-in the user did not start posts no password while a refusal holds it back")
    func refusedPasswordWaitsOutItsRefusal() async {
        let service = Self.serviceURL()
        let outcome = await signIn(service, refusals: 1) {
            Self.enqueueSignInForm(for: service)
        }
        guard case .failure(SSOLoginError.signInWaiting) = outcome.result else {
            Issue.record("expected signInWaiting, got \(outcome.result)")
            return
        }
        #expect(SSOServerStub.requests.map(\.url) == [service, Self.loginURL])
        #expect(outcome.refusals.count == 1)
    }

    @Test("a refusal in a sign-in the user did not start is counted")
    func silentRefusalIsCounted() async {
        let service = Self.serviceURL()
        let outcome = await signIn(service) {
            Self.enqueueSignInForm(for: service)
            Self.enqueueSignInForm(for: service)
            SSOServerStub.enqueue(.page(Pages.ssoam2Login), for: Self.postURL)
        }
        guard case .failure(SSOLoginError.signInNotAccepted) = outcome.result else {
            Issue.record("expected signInNotAccepted, got \(outcome.result)")
            return
        }
        #expect(posts.count == 1)
        #expect(outcome.refusals.count == 1)
        #expect(outcome.refusals.last == Self.now)
    }

    @Test("once a refusal's wait is over, a sign-in the user did not start posts again, and its success clears the refusals")
    func silentSignInPostsAgainAfterTheWait() async {
        let service = Self.serviceURL()
        let wait = StoredPasswordLockoutBackoff.retryDelay(afterRefusals: 1)
        let outcome = await signIn(service, refusals: 1, lastRefusal: Self.now.addingTimeInterval(-wait)) {
            Self.enqueueSignInForm(for: service)
            Self.enqueueSignInForm(for: service)
            SSOServerStub.enqueue(.page(Self.servicePage), for: Self.postURL)
            SSOServerStub.enqueue(.redirect(to: "/Home/Index"), for: Self.probeURL)
        }
        guard case .success(true) = outcome.result else {
            Issue.record("expected a sign-in, got \(outcome.result)")
            return
        }
        #expect(posts.count == 1)
        #expect(outcome.refusals.count == 0)
    }

    @Test("a refusal after the three quick tries is counted on, so the next waits six hours")
    func refusalAfterTheQuickTriesCountsOn() async {
        let service = Self.serviceURL()
        let quickTries = StoredPasswordLockoutBackoff.quickRetries.count
        let wait = StoredPasswordLockoutBackoff.retryDelay(afterRefusals: quickTries)
        let outcome = await signIn(service, refusals: quickTries, lastRefusal: Self.now.addingTimeInterval(-wait)) {
            Self.enqueueSignInForm(for: service)
            Self.enqueueSignInForm(for: service)
            SSOServerStub.enqueue(.page(Pages.ssoam2Login), for: Self.postURL)
        }
        guard case .failure(SSOLoginError.signInNotAccepted) = outcome.result else {
            Issue.record("expected signInNotAccepted, got \(outcome.result)")
            return
        }
        #expect(outcome.refusals.count == quickTries + 1)
        #expect(StoredPasswordLockoutBackoff.retryDelay(afterRefusals: quickTries + 1) == 6 * 60 * 60)
    }

    @Test("a sign-in the user did not start that a live session lets through leaves the refusals")
    func liveSessionLeavesTheRefusals() async {
        let service = Self.serviceURL()
        let outcome = await signIn(service, refusals: 1, lastRefusal: .distantPast) {
            SSOServerStub.enqueue(.page(Self.servicePage), for: service)
            SSOServerStub.enqueue(.redirect(to: "/Home/Index"), for: Self.probeURL)
        }
        guard case .success(true) = outcome.result else {
            Issue.record("expected a sign-in, got \(outcome.result)")
            return
        }
        #expect(posts.isEmpty)
        #expect(outcome.refusals.count == 1)
    }

    /// The stub reads no cookies, so the jar shows only whether the sign-in ended the SSO session.
    static func sessionSignedInToSSO() throws -> (session: URLSession, jar: HTTPCookieStorage) {
        let jar = HTTPCookieStorage.sharedCookieStorage(forGroupContainerIdentifier: "test.\(UUID().uuidString)")
        jar.cookieAcceptPolicy = .always
        jar.setCookie(try SchoolDeviceTests.ssoSession())
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SSOServerStub.self]
        config.httpCookieStorage = jar
        return (URLSession(configuration: config), jar)
    }

    static func enqueueLiveSessionThenSignIn(for service: URL, posts: Int = 1) {
        SSOServerStub.reset()
        for _ in 0..<posts {
            SSOServerStub.enqueue(.page(servicePage), for: service)
            enqueueSignInForm(for: service)
            SSOServerStub.enqueue(.page(servicePage), for: postURL)
            SSOServerStub.enqueue(.redirect(to: "/Home/Index"), for: probeURL)
        }
    }

    static func retry(
        _ service: URL, on session: URLSession, mayPost: () -> Bool = { true }
    ) async -> Result<SSOLoginService.SignInAgainOutcome, Error> {
        await result {
            try await SSOLoginService.signInAgain(
                session: session, serviceURL: service, studentId: "B00000000", password: "unused",
                for: testSignIn, now: { Self.now }, mayPost: mayPost
            )
        }
    }

    @MainActor
    private final class TypedSignIn {
        var isUnderWay = false
    }

    @Test("a retry behind which a sign-in was typed while it waited for the lock posts nothing and leaves the session",
          .timeLimit(.minutes(5)))
    func retryBehindATypedSignInPostsNothing() async throws {
        let service = Self.serviceURL()
        let (session, jar) = try Self.sessionSignedInToSSO()
        Self.enqueueLiveSessionThenSignIn(for: service)
        let typed = TypedSignIn()

        let outcome = await withRefusals(1, last: .distantPast) { () async -> Result<SSOLoginService.SignInAgainOutcome, Error> in
            let retrying = await SchoolPasswordPosts.postingStoredPassword(for: testSignIn) {
                let retrying = Task { await Self.retry(service, on: session) { !typed.isUnderWay } }
                await Self.waitForAQueuedPost()
                typed.isUnderWay = true
                return retrying
            }
            return await retrying.value
        }

        guard case .success(.heldBack) = outcome else {
            Issue.record("expected no sign-in, got \(outcome)")
            return
        }
        #expect(SSOServerStub.requests.isEmpty)
        #expect(jar.cookies?.count == 1)
    }

    @Test("a retry of a refused stored password ends a live session and posts it, and the school's yes leaves the refusals")
    func retryPostsPastALiveSession() async throws {
        let service = Self.serviceURL()
        let (session, jar) = try Self.sessionSignedInToSSO()
        jar.setCookie(try SchoolDeviceTests.identity("known"))
        Self.enqueueLiveSessionThenSignIn(for: service)

        let (outcome, refusals) = await withRefusals(1, last: .distantPast) { () async -> (Result<SSOLoginService.SignInAgainOutcome, Error>, Int) in
            (await Self.retry(service, on: session), SchoolPasswordPosts.storedPasswordRefusals.count)
        }

        guard case .success(.signedIn) = outcome else {
            Issue.record("expected a sign-in, got \(outcome)")
            return
        }
        #expect(posts.map(\.url) == [Self.postURL])
        #expect(posts.first?.body.contains("Password=unused") == true)
        #expect(jar.cookies?.map(\.value) == ["known"], "the SSO session ends and the device stays")
        #expect(refusals == 1)
    }

    /// The school's yes alone settles nothing: a Moodle token sign-in refused after it would
    /// otherwise count from one again, and the stored password would go out every ten seconds.
    @Test("retries the school takes but whose Moodle token sign-in is refused wait longer each time")
    func retriesWithARefusedHarvestBackOff() async throws {
        let service = Self.serviceURL()
        let (session, _) = try Self.sessionSignedInToSSO()
        Self.enqueueLiveSessionThenSignIn(for: service, posts: 3)
        let device = StoredPasswordRetryTests.Device(harvests: .init(refusing: 4)) { studentId, password, signIn, mayPost in
            try await SSOLoginService.signInAgain(
                session: session, serviceURL: service, studentId: studentId, password: password, for: signIn,
                mayPost: mayPost
            ).leavesSchoolSignedIn
        }

        try await StoredPasswordRetryTests.signedIn(refusals: 0, last: nil) { _ in
            await device.auth.ensureBackendSignedIn()
            for (step, wait) in [10, 60, 300].enumerated() {
                device.handOnTheWait()
                try await device.sleeper.waitUntilArmed(atLeast: step + 1)
                let attempt = try #require(device.auth.storedPasswordRetry)
                device.advance(by: TimeInterval(wait))
                await device.sleeper.fire()
                await attempt.value
            }
            device.handOnTheWait()
            try await device.sleeper.waitUntilArmed(atLeast: 4)
            #expect(SchoolPasswordPosts.storedPasswordRefusals.count == 4)
        }

        #expect(await device.sleeper.requestedDurations == [.seconds(10), .seconds(60), .seconds(300), .seconds(6 * 60 * 60)])
        #expect(posts.count == 3)
        #expect(device.harvests.count == 4)
    }

    @Test("a retry whose refusal was settled while it waited for the lock posts nothing and keeps the session",
          .timeLimit(.minutes(5)))
    func retryAfterTheRefusalWasSettledPostsNothing() async throws {
        let service = Self.serviceURL()
        let (session, jar) = try Self.sessionSignedInToSSO()
        Self.enqueueLiveSessionThenSignIn(for: service)

        let outcome = await withRefusals(1, last: .distantPast) { () async -> Result<SSOLoginService.SignInAgainOutcome, Error> in
            let retrying = await SchoolPasswordPosts.postingStoredPassword(for: testSignIn) {
                let retrying = Task { await Self.retry(service, on: session) }
                await Self.waitForAQueuedPost()
                SchoolPasswordPosts.forgetStoredPasswordRefusals(for: testSignIn)
                return retrying
            }
            return await retrying.value
        }

        guard case .success(.refusalSettledMeanwhile) = outcome else {
            Issue.record("expected a sign-in, got \(outcome)")
            return
        }
        #expect(SSOServerStub.requests.isEmpty)
        #expect(jar.cookies?.count == 1)
    }

    @Test("a retry that another refusal overtook while it waited for the lock sends nothing and leaves the session",
          .timeLimit(.minutes(5)))
    func retryARefusalOvertookWaitsWithoutTouchingTheSession() async throws {
        let service = Self.serviceURL()
        let (session, jar) = try Self.sessionSignedInToSSO()
        Self.enqueueLiveSessionThenSignIn(for: service)

        let outcome = await withRefusals(1, last: .distantPast) { () async -> Result<SSOLoginService.SignInAgainOutcome, Error> in
            let retrying = await SchoolPasswordPosts.postingStoredPassword(for: testSignIn) {
                let retrying = Task { await Self.retry(service, on: session) }
                await Self.waitForAQueuedPost()
                SchoolPasswordPosts.noteStoredPasswordRefused(at: Self.now, for: testSignIn)
                return retrying
            }
            return await retrying.value
        }

        guard case .failure(SSOLoginError.signInWaiting) = outcome else {
            Issue.record("expected signInWaiting, got \(outcome)")
            return
        }
        #expect(SSOServerStub.requests.isEmpty)
        #expect(jar.cookies?.count == 1)
    }

    @Test("a password POST that fails on the network is no refusal")
    func networkFailureIsNoRefusal() async {
        let service = Self.serviceURL()
        let outcome = await signIn(service) {
            Self.enqueueSignInForm(for: service)
            Self.enqueueSignInForm(for: service)
            SSOServerStub.enqueue(.failure(.notConnectedToInternet), for: Self.postURL)
        }
        guard case .failure = outcome.result else {
            Issue.record("expected a failure, got \(outcome.result)")
            return
        }
        #expect(posts.count == 1)
        #expect(outcome.refusals.count == 0)
    }

    @Test("a sign-in the user starts posts at once while refusals hold the others back, and clears them")
    func interactiveSignInClearsTheRefusals() async {
        let service = Self.serviceURL()
        let outcome = await signIn(service, interactive: true, refusals: 4) {
            Self.enqueueSignInForm(for: service)
            Self.enqueueSignInForm(for: service)
            SSOServerStub.enqueue(.page(Self.servicePage), for: Self.postURL)
            SSOServerStub.enqueue(.redirect(to: "/Home/Index"), for: Self.probeURL)
        }
        guard case .success(true) = outcome.result else {
            Issue.record("expected a sign-in, got \(outcome.result)")
            return
        }
        #expect(posts.count == 1)
        #expect(outcome.refusals.count == 0)
    }

    @Test("a sign-in the user did not start, refused with a message about the password, fails with the school's reason and is counted")
    func automaticWrongPasswordIsARefusal() async {
        let service = Self.serviceURL()
        let outcome = await signIn(service) {
            Self.enqueueSignInForm(for: service)
            Self.enqueueSignInForm(for: service)
            SSOServerStub.enqueue(.page(Pages.ssoam2LoginRejected), for: Self.postURL)
        }
        guard case .failure(SSOLoginError.loginFailed(let reason)) = outcome.result else {
            Issue.record("expected loginFailed, got \(outcome.result)")
            return
        }
        #expect(reason == Pages.ssoam2WrongPassword)
        #expect(outcome.refusals.count == 1)
        #expect(outcome.wrongPassword)
    }

    @Test("a sign-in the user did not start, refused with a message that is not about the password, is quiet and counted")
    func automaticOtherRefusalIsQuiet() async {
        let service = Self.serviceURL()
        let captcha = Pages.ssoam2LoginRejected.replacingOccurrences(of: Pages.ssoam2WrongPassword, with: "請先完成驗證碼再輸入密碼")
        let outcome = await signIn(service, wrongPassword: true) {
            Self.enqueueSignInForm(for: service)
            Self.enqueueSignInForm(for: service)
            SSOServerStub.enqueue(.page(captcha), for: Self.postURL)
        }
        guard case .failure(SSOLoginError.signInNotAccepted) = outcome.result else {
            Issue.record("expected signInNotAccepted, got \(outcome.result)")
            return
        }
        #expect(outcome.refusals.count == 1)
        #expect(!outcome.wrongPassword)
    }

    @Test("a sign-in the user did not start, held back after the school said the password is wrong, still says so")
    func waitAfterAWrongPasswordAsksAgain() async {
        let service = Self.serviceURL()
        let outcome = await signIn(service, refusals: 1, wrongPassword: true) {
            Self.enqueueSignInForm(for: service)
        }
        guard case .failure(SSOLoginError.loginFailed) = outcome.result else {
            Issue.record("expected loginFailed, got \(outcome.result)")
            return
        }
        #expect(outcome.refusals.count == 1)
    }

    @Test("a rejected password fails with the school's reason, shown in the sign-in's message")
    func rejectionCarriesTheSchoolsReason() async {
        let service = Self.serviceURL()
        let outcome = await signIn(service, interactive: true) {
            Self.enqueueSignInForm(for: service)
            Self.enqueueSignInForm(for: service)
            SSOServerStub.enqueue(.page(Pages.ssoam2LoginRejected), for: Self.postURL)
        }
        guard case .failure(SSOLoginError.loginFailed(let reason)) = outcome.result else {
            Issue.record("expected loginFailed, got \(outcome.result)")
            return
        }
        #expect(reason == Pages.ssoam2WrongPassword)
        #expect(SSOLoginError.loginFailed(reason: reason).localizedDescription
            == String(format: String(localized: "error_sso_sign_in_failed_with_reason"), Pages.ssoam2WrongPassword))
    }

    @Test("a rejection without a message on the page keeps the generic message")
    func rejectionWithoutAReasonKeepsTheGenericMessage() async {
        let service = Self.serviceURL()
        let outcome = await signIn(service, interactive: true) {
            Self.enqueueSignInForm(for: service)
            Self.enqueueSignInForm(for: service)
            SSOServerStub.enqueue(.page(Pages.ssoam2Login), for: Self.postURL)
        }
        guard case .failure(SSOLoginError.loginFailed(let reason)) = outcome.result else {
            Issue.record("expected loginFailed, got \(outcome.result)")
            return
        }
        #expect(reason == nil)
        let generic = String(localized: "error_sso_sign_in_failed")
        #expect(SSOLoginError.loginFailed(reason: nil).localizedDescription == generic)
        #expect(SSOLoginError.loginFailed(reason: "").localizedDescription == generic)
    }

    @Test("a mistyped password in a sign-in the user starts is not counted")
    func interactiveRejectionIsNotCounted() async {
        let service = Self.serviceURL()
        let outcome = await signIn(service, interactive: true) {
            Self.enqueueSignInForm(for: service)
            Self.enqueueSignInForm(for: service)
            SSOServerStub.enqueue(.page(Pages.ssoam2Login), for: Self.postURL)
        }
        guard case .failure(SSOLoginError.loginFailed) = outcome.result else {
            Issue.record("expected loginFailed, got \(outcome.result)")
            return
        }
        #expect(outcome.refusals.count == 0)
    }

    @MainActor
    private final class FailureLog {
        var errors: [any Error] = []
    }

    @Test("a sign-in that was cancelled or may not post leaves nothing in the log, and a failed one is logged")
    func cancelledSignInIsNotLogged() async {
        let cancelled = Self.serviceURL()
        let failed = Self.serviceURL()
        let signedOut = Self.serviceURL()
        SSOServerStub.reset()
        SSOServerStub.enqueue(.failure(.cancelled), for: cancelled)
        Self.enqueueSignInForm(for: signedOut)
        SSOServerStub.enqueue(.failure(.timedOut), for: failed)
        let log = FailureLog()
        func loggedSignIn(_ service: URL, postsPassword: Bool = true) async -> Result<Bool, Error> {
            await Self.result {
                try await SSOLoginService.ensureServiceLogin(
                    session: SSOServerStub.session(), serviceURL: service, studentId: "B00000000",
                    password: "unused", for: testSignIn, postsPassword: postsPassword,
                    logFailure: { log.errors.append($0) }
                )
            }
        }

        let ended = await withRefusals(0) { await loggedSignIn(cancelled) }
        _ = await withRefusals(0) { await loggedSignIn(signedOut, postsPassword: false) }
        #expect(log.errors.isEmpty)
        let timedOut = await withRefusals(0) { await loggedSignIn(failed) }

        guard case .failure(let endedError) = ended, case .failure = timedOut else {
            Issue.record("expected two failures, got \(ended) and \(timedOut)")
            return
        }
        #expect(AppLogger.isCancellation(endedError))
        #expect(log.errors.map { ($0 as? URLError)?.code } == [.timedOut])
        #expect(AppLogger.isCancellation(CancellationError()))
    }

    actor HarvestLog {
        private(set) var calls = 0
        func record() { calls += 1 }
    }

    private final class StoredPassword: @unchecked Sendable {
        private let lock = NSLock()
        private var value: String

        init(_ value: String) { self.value = value }

        var current: String {
            get { lock.withLock { value } }
            set { lock.withLock { value = newValue } }
        }
    }

    private func tokenService(
        log: HarvestLog,
        failure: MoodleWebserviceError?,
        posted: Bool = true,
        stored: StoredPassword = StoredPassword("unused"),
        token: OSAllocatedUnfairLock<String?> = OSAllocatedUnfairLock(initialState: nil),
        now: @escaping @Sendable () -> Date = { Date() },
        signIns: SignInSeries = SignInSeries(),
        duringHarvest: @escaping @Sendable () async -> Void = {}
    ) -> MoodleTokenService {
        MoodleTokenService(
            storedCredentials: { (studentId: "b00000000", password: stored.current) },
            tokens: MoodleTokenService.TokenStore(
                load: { token.withLock { $0 } },
                save: { triple in token.withLock { $0 = triple.wstoken } },
                drop: { token.withLock { $0 = nil } }
            ),
            harvest: { _, _ in
                await log.record()
                await duringHarvest()
                if let failure { throw failure }
                return MoodleTokenService.TokenTriple(signature: "", wstoken: "new", privatetoken: nil, postedPassword: posted)
            },
            now: now,
            signIns: signIns
        )
    }

    @Test("a renewal the school refused holds back the next until its wait is over")
    func refusedRenewalWaits() async {
        let log = HarvestLog()
        let start = Date(timeIntervalSince1970: 1_000_000)
        let clock = OSAllocatedUnfairLock(initialState: start)
        let service = tokenService(
            log: log, failure: .ssoLoginRejected(reason: "帳號或密碼錯誤"), now: { clock.withLock { $0 } }
        )
        let refusals = await withRefusals(0) { () async -> (count: Int, last: Date?) in
            await #expect(throws: MoodleWebserviceError.ssoLoginRejected(reason: "帳號或密碼錯誤")) {
                try await service.refreshTokenIfNeeded()
            }
            clock.withLock { $0 += StoredPasswordLockoutBackoff.retryDelay(afterRefusals: 1) - 1 }
            await #expect(throws: MoodleWebserviceError.ssoLoginRejected(reason: nil)) {
                try await service.refreshTokenIfNeeded()
            }
            #expect(await log.calls == 1)
            clock.withLock { $0 += 1 }
            _ = try? await service.refreshTokenIfNeeded()
            return SchoolPasswordPosts.storedPasswordRefusals
        }
        #expect(await log.calls == 2)
        #expect(refusals.count == 2)
        #expect(refusals.last == start.addingTimeInterval(StoredPasswordLockoutBackoff.retryDelay(afterRefusals: 1)))
    }

    @Test("a renewal answered with the sign-in page and no word about the password is counted, and its wait is quiet")
    func renewalNotAcceptedWaitsQuietly() async {
        let log = HarvestLog()
        let start = Date(timeIntervalSince1970: 1_000_000)
        let clock = OSAllocatedUnfairLock(initialState: start)
        let service = tokenService(log: log, failure: .signInNotAccepted, now: { clock.withLock { $0 } })
        let refusals = await withRefusals(0, wrongPassword: true) { () async -> (count: Int, last: Date?) in
            await #expect(throws: MoodleWebserviceError.signInNotAccepted) {
                try await service.refreshTokenIfNeeded()
            }
            await #expect(throws: MoodleWebserviceError.signInWaiting) {
                try await service.refreshTokenIfNeeded()
            }
            return SchoolPasswordPosts.storedPasswordRefusals
        }
        #expect(await log.calls == 1)
        #expect(refusals.count == 1)
    }

    @Test("after the three quick tries were refused, a renewal waits six hours")
    func renewalAfterTheQuickTriesWaitsSixHours() async {
        let log = HarvestLog()
        let start = Date(timeIntervalSince1970: 1_000_000)
        let clock = OSAllocatedUnfairLock(initialState: start)
        let service = tokenService(log: log, failure: .ssoLoginRejected(reason: nil), now: { clock.withLock { $0 } })
        let quickTries = StoredPasswordLockoutBackoff.quickRetries.count
        let lastQuickWait = StoredPasswordLockoutBackoff.retryDelay(afterRefusals: quickTries)
        let refusals = await withRefusals(quickTries, last: start.addingTimeInterval(-lastQuickWait)) {
            () async -> (count: Int, last: Date?) in
            _ = try? await service.refreshTokenIfNeeded()
            clock.withLock { $0 += 6 * 60 * 60 - 1 }
            _ = try? await service.refreshTokenIfNeeded()
            #expect(await log.calls == 1)
            clock.withLock { $0 += 1 }
            _ = try? await service.refreshTokenIfNeeded()
            return SchoolPasswordPosts.storedPasswordRefusals
        }
        #expect(await log.calls == 2)
        #expect(refusals.count == quickTries + 2)
    }

    @Test("a renewal the school accepts once the wait is over clears the refusals")
    func acceptedRenewalClearsTheRefusals() async {
        let log = HarvestLog()
        let service = tokenService(log: log, failure: nil)
        let (token, refusals) = await withRefusals(2, last: .distantPast) {
            () async -> (String?, (count: Int, last: Date?)) in
            (try? await service.refreshTokenIfNeeded(), SchoolPasswordPosts.storedPasswordRefusals)
        }
        #expect(token == "new")
        #expect(refusals.count == 0)
        #expect(refusals.last == nil)
    }

    @Test("a renewal that ran on a password replaced meanwhile is not counted")
    func renewalOnAReplacedPasswordIsNotCounted() async {
        let log = HarvestLog()
        let stored = StoredPassword("old")
        let service = tokenService(log: log, failure: .ssoLoginRejected(reason: nil), stored: stored) {
            stored.current = "new"
        }
        let refusals = await withRefusals(0) {
            await #expect(throws: MoodleWebserviceError.ssoLoginRejected(reason: nil)) {
                try await service.refreshTokenIfNeeded()
            }
            return SchoolPasswordPosts.storedPasswordRefusals.count
        }
        #expect(refusals == 0)
    }

    @Test("a renewal that fails for another reason is not counted, and the next waits out a pause")
    func otherRenewalFailuresPause() async {
        let log = HarvestLog()
        let clock = OSAllocatedUnfairLock(initialState: Date(timeIntervalSince1970: 1_000_000))
        let service = tokenService(log: log, failure: .httpStatus(code: 503), now: { clock.withLock { $0 } })
        let refusals = await withRefusals(0) {
            for _ in 0..<2 {
                await #expect(throws: MoodleWebserviceError.httpStatus(code: 503)) {
                    try await service.refreshTokenIfNeeded()
                }
            }
            #expect(await log.calls == 1)
            clock.withLock { $0 += CredentialPost.unansweredPause }
            _ = try? await service.refreshTokenIfNeeded()
            return SchoolPasswordPosts.storedPasswordRefusals.count
        }
        #expect(refusals == 0)
        #expect(await log.calls == 2)
    }

    @Test("a renewal that failed on the network starts no pause and is not counted")
    func networkFailureStartsNoPause() async {
        let log = HarvestLog()
        let service = tokenService(log: log, failure: .transientNetwork(underlying: "offline"))
        let refusals = await withRefusals(0) {
            for _ in 0..<2 { _ = try? await service.refreshTokenIfNeeded() }
            return SchoolPasswordPosts.storedPasswordRefusals.count
        }
        #expect(refusals == 0)
        #expect(await log.calls == 2)
    }

    @Test("a sign-out ends the pause a failed renewal started")
    func signOutEndsThePause() async {
        let log = HarvestLog()
        let service = tokenService(log: log, failure: .httpStatus(code: 503))
        _ = await withRefusals(0) {
            _ = try? await service.refreshTokenIfNeeded()
            await service.signOut()
            _ = try? await service.refreshTokenIfNeeded()
        }
        #expect(await log.calls == 2)
    }

    @Test("a renewal still running is shared, and a later one gets its result")
    func renewalServesEveryCallerThatMetTheOldToken() async {
        let log = HarvestLog()
        let token = OSAllocatedUnfairLock<String?>(initialState: "old")
        let released = OSAllocatedUnfairLock(initialState: false)
        let service = tokenService(log: log, failure: nil, token: token) {
            while !released.withLock({ $0 }) { try? await Task.sleep(for: .milliseconds(5)) }
        }
        let answers = await withRefusals(0) { () async -> [String?] in
            async let first = try? service.refreshTokenIfNeeded(replacing: "old")
            while await log.calls == 0 { try? await Task.sleep(for: .milliseconds(5)) }
            async let second = try? service.refreshTokenIfNeeded(replacing: "old")
            try? await Task.sleep(for: .milliseconds(100))
            released.withLock { $0 = true }
            let together = await [first, second]
            return together + [try? await service.refreshTokenIfNeeded(replacing: "old")]
        }
        #expect(answers == ["new", "new", "new"])
        #expect(token.withLock { $0 } == "new")
        #expect(await log.calls == 1)
    }

    @Test("a harvest gives up on a server that trickles its answer after a minute")
    func harvestTimesOut() {
        let config = MoodleTokenHarvest.harvestConfiguration()
        #expect(config.timeoutIntervalForResource == 60)
        #expect(config.timeoutIntervalForRequest == 20)
        #expect(config.httpCookieStorage === HTTPCookieStorage.shared)
    }

    @Test("a harvest past its deadline fails as a request timeout does")
    func aHarvestPastItsDeadlineFails() async {
        let service = MoodleTokenService(
            storedCredentials: { (studentId: "b00000000", password: "unused") },
            tokens: MoodleTokenService.TokenStore(load: { nil }, save: { _ in }, drop: {}),
            harvest: { _, _ in
                try await Task.sleep(for: .seconds(5))
                return MoodleTokenService.TokenTriple(signature: "", wstoken: "late", privatetoken: nil)
            },
            harvestDeadline: .milliseconds(100),
            signIns: SignInSeries()
        )
        _ = await withRefusals(0) {
            let started = ContinuousClock.now
            await #expect(throws: MoodleWebserviceError.network(URLError(.timedOut))) {
                try await service.refreshTokenIfNeeded()
            }
            #expect(ContinuousClock.now - started < .seconds(3))
        }
    }

    @Test("a failed renewal leaves no rejected token behind")
    func failedRenewalDropsTheRejectedToken() async {
        let log = HarvestLog()
        let token = OSAllocatedUnfairLock<String?>(initialState: "old")
        let service = tokenService(log: log, failure: .transientNetwork(underlying: "offline"), token: token)
        _ = await withRefusals(0) {
            await #expect(throws: MoodleWebserviceError.transientNetwork(underlying: "offline")) {
                try await service.refreshTokenIfNeeded(replacing: "old")
            }
        }
        #expect(token.withLock { $0 } == nil)
        #expect(await log.calls == 1)
    }

    static func result<T>(_ body: () async throws -> T) async -> Result<T, Error> {
        do {
            return .success(try await body())
        } catch {
            return .failure(error)
        }
    }

    private static func waitForAQueuedPost() async {
        while await SchoolPasswordPosts.storedPasswordPostsWaiting() == 0 {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    private func automaticSignIn(_ serviceURL: URL) async -> Result<Bool, Error> {
        await Self.result {
            try await SSOLoginService.ensureServiceLogin(
                session: SSOServerStub.session(),
                serviceURL: serviceURL,
                studentId: "B00000000",
                password: "unused", for: testSignIn,
                now: { Self.now }
            )
        }
    }

    @Test("an automatic sign-in waits while a renewal posts the stored password, and posts none once it is refused")
    func automaticSignInWaitsForARenewalsPost() async {
        let service = Self.serviceURL()
        SSOServerStub.reset()
        Self.enqueueSignInForm(for: service)
        Self.enqueueSignInForm(for: service)
        SSOServerStub.enqueue(.page(Pages.ssoam2Login), for: Self.postURL)
        let log = HarvestLog()
        let answered = OSAllocatedUnfairLock(initialState: false)
        let renewal = tokenService(log: log, failure: .ssoLoginRejected(reason: nil), now: { Self.now }, duringHarvest: {
            while !answered.withLock({ $0 }) { try? await Task.sleep(for: .milliseconds(5)) }
        })
        let (signIn, refusals) = await withRefusals(0) { () async -> (Result<Bool, Error>, Int) in
            async let renewing = try? renewal.refreshTokenIfNeeded()
            while await log.calls == 0 { try? await Task.sleep(for: .milliseconds(5)) }
            async let signingIn = automaticSignIn(service)
            for _ in 0..<100 where posts.isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
            answered.withLock { $0 = true }
            _ = await renewing
            return (await signingIn, SchoolPasswordPosts.storedPasswordRefusals.count)
        }
        guard case .failure(SSOLoginError.loginFailed) = signIn else {
            Issue.record("expected loginFailed, got \(signIn)")
            return
        }
        #expect(posts.isEmpty)
        #expect(await log.calls == 1)
        #expect(refusals == 1)
    }

    @Test("a renewal waits while an automatic sign-in posts the stored password, and harvests nothing once it is refused", .timeLimit(.minutes(5)))
    func renewalWaitsForAnAutomaticSignInsPost() async {
        let log = HarvestLog()
        let renewal = tokenService(log: log, failure: nil, now: { Self.now })
        let (outcome, harvests) = await withRefusals(0) { () async -> (Result<String, Error>, Int) in
            let renewing = await SchoolPasswordPosts.postingStoredPassword(for: testSignIn) {
                let renewing = Task { await Self.result { try await renewal.refreshTokenIfNeeded() } }
                await Self.waitForAQueuedPost()
                SchoolPasswordPosts.setStoredPasswordRefusals((1, Self.now), for: testSignIn)
                return renewing
            }
            return (await renewing.value, await log.calls)
        }
        guard case .failure(MoodleWebserviceError.signInWaiting) = outcome else {
            Issue.record("expected signInWaiting, got \(outcome)")
            return
        }
        #expect(harvests == 0)
    }

    @Test("a renewal that a sign-out overtook while it waited for the lock harvests nothing", .timeLimit(.minutes(5)))
    func renewalASignOutOvertookHarvestsNothing() async {
        let log = HarvestLog()
        let signIns = SignInSeries()
        let renewal = tokenService(log: log, failure: nil, signIns: signIns)
        let (outcome, harvests) = await withRefusals(0) { () async -> (Result<String, Error>, Int) in
            let renewing = await SchoolPasswordPosts.postingStoredPassword(for: testSignIn) {
                let renewing = Task { await Self.result { try await renewal.refreshTokenIfNeeded() } }
                await Self.waitForAQueuedPost()
                signIns.end()
                await renewal.signOut()
                return renewing
            }
            return (await renewing.value, await log.calls)
        }
        guard case .failure = outcome else {
            Issue.record("expected a failure, got \(outcome)")
            return
        }
        #expect(harvests == 0)
    }

    @Test("a caller whose sign-in ended reads no token and starts no renewal for the account after it")
    func endedCallerTouchesNoToken() async {
        let log = HarvestLog()
        let signIns = SignInSeries()
        let stored = OSAllocatedUnfairLock<String?>(initialState: "next account's")
        let service = tokenService(log: log, failure: nil, token: stored, signIns: signIns)
        let ended = signIns.currentSignIn
        signIns.end()

        #expect(await service.currentToken(for: ended) == nil)
        await #expect(throws: CancellationError.self) {
            try await service.refreshTokenIfNeeded(replacing: "next account's", for: ended)
        }
        #expect(await log.calls == 0)
        #expect(stored.withLock { $0 } == "next account's")
    }

    @Test("a sign-in the user typed does not wait for an automatic post of the stored password", .timeLimit(.minutes(5)))
    func typedSignInsDoNotWaitForTheStoredPasswordsPosts() async {
        let service = Self.serviceURL()
        SSOServerStub.reset()
        Self.enqueueSignInForm(for: service)
        Self.enqueueSignInForm(for: service)
        SSOServerStub.enqueue(.page(Self.servicePage), for: Self.postURL)
        SSOServerStub.enqueue(.redirect(to: "/Home/Index"), for: Self.probeURL)
        let log = HarvestLog()
        let tokens = tokenService(log: log, failure: nil)
        let (signedIn, token) = await withRefusals(0) { () async -> (Result<Bool, Error>, String?) in
            await SchoolPasswordPosts.postingStoredPassword(for: testSignIn) {
                let signedIn = await Self.result {
                    try await SSOLoginService.ensureServiceLogin(
                        session: SSOServerStub.session(),
                        serviceURL: service,
                        studentId: "B00000000",
                        password: "typed", for: testSignIn,
                        interactive: true
                    )
                }
                return (signedIn, try? await tokens.obtainToken(studentId: "B00000000", password: "typed", for: testSignIn))
            }
        }
        guard case .success(true) = signedIn else {
            Issue.record("expected a sign-in, got \(signedIn)")
            return
        }
        #expect(token == "new")
    }

    func pageWalk(log: HarvestLog, from page: String, at url: URL) -> MoodleTokenService {
        MoodleTokenService(
            storedCredentials: { (studentId: "b00000000", password: "unused") },
            tokens: .init(load: { nil }, save: { _ in }, drop: {}),
            harvest: { studentId, password in
                await log.record()
                return try await MoodleTokenHarvest.resolveTokenTriple(
                    session: SSOServerStub.session(),
                    data: Data(page.utf8),
                    responseURL: url,
                    studentId: studentId,
                    password: password,
                    remainingSteps: 6
                )
            },
            signIns: SignInSeries()
        )
    }

    @Test("a sign-in page without its form pauses the renewal and is not counted")
    func signInPageWithoutItsFormIsNotCounted() async {
        SSOServerStub.reset()
        let log = HarvestLog()
        let renewal = pageWalk(log: log, from: Pages.maintenance, at: Self.loginURL)
        let (first, refusals) = await withRefusals(0) { () async -> (Result<String, Error>, Int) in
            let first = await Self.result { try await renewal.refreshTokenIfNeeded() }
            _ = try? await renewal.refreshTokenIfNeeded()
            return (first, SchoolPasswordPosts.storedPasswordRefusals.count)
        }
        guard case .failure(MoodleWebserviceError.malformedResponse) = first else {
            Issue.record("expected malformedResponse, got \(first)")
            return
        }
        #expect(refusals == 0)
        #expect(posts.isEmpty)
        #expect(await log.calls == 1)
    }

    @Test("the school's refusal of a password the renewal posted is counted")
    func refusalOfAPostedPasswordIsCounted() async {
        SSOServerStub.reset()
        SSOServerStub.enqueue(.page(Pages.ssoam2LoginRejected), for: Self.postURL)
        let log = HarvestLog()
        let renewal = pageWalk(log: log, from: Pages.ssoam2Login, at: Self.loginURL)
        let (outcome, refusals) = await withRefusals(0) { () async -> (Result<String, Error>, Int) in
            (await Self.result { try await renewal.refreshTokenIfNeeded() }, SchoolPasswordPosts.storedPasswordRefusals.count)
        }
        guard case .failure(MoodleWebserviceError.ssoLoginRejected(let reason)) = outcome else {
            Issue.record("expected ssoLoginRejected, got \(outcome)")
            return
        }
        #expect(reason == Pages.ssoam2WrongPassword)
        #expect(refusals == 1)
        #expect(posts.map(\.url) == [Self.postURL])
    }

    static func tokenPage(_ token: String) -> String {
        let triple = Data("signature:::\(token):::private-token".utf8).base64EncodedString()
        return #"<script>window.location = "moodlemobile://token=\#(triple)";</script>"#
    }

    @Test("a renewal whose token comes without a post of the password leaves the refusals")
    func tokenWithoutAPostLeavesTheRefusals() async throws {
        SSOServerStub.reset()
        let log = HarvestLog()
        let launch = try #require(URL(string: "https://moodle.stub.invalid/admin/tool/mobile/launch.php"))
        let renewal = pageWalk(log: log, from: Self.tokenPage("live-session-token"), at: launch)
        let (outcome, refusals) = await withRefusals(1, last: .distantPast) { () async -> (Result<String, Error>, Int) in
            (await Self.result { try await renewal.refreshTokenIfNeeded() }, SchoolPasswordPosts.storedPasswordRefusals.count)
        }
        guard case .success("live-session-token") = outcome else {
            Issue.record("expected the token, got \(outcome)")
            return
        }
        #expect(posts.isEmpty)
        #expect(refusals == 1)
    }

    @Test("a renewal whose posted password the school takes clears the refusals")
    func acceptedPostOfARenewalClearsTheRefusals() async {
        SSOServerStub.reset()
        SSOServerStub.enqueue(.page(Self.tokenPage("posted-token")), for: Self.postURL)
        let log = HarvestLog()
        let renewal = pageWalk(log: log, from: Pages.ssoam2Login, at: Self.loginURL)
        let (outcome, refusals) = await withRefusals(1, last: .distantPast) { () async -> (Result<String, Error>, Int) in
            (await Self.result { try await renewal.refreshTokenIfNeeded() }, SchoolPasswordPosts.storedPasswordRefusals.count)
        }
        guard case .success("posted-token") = outcome else {
            Issue.record("expected the token, got \(outcome)")
            return
        }
        #expect(posts.map(\.url) == [Self.postURL])
        #expect(refusals == 0)
    }

    @Test("a posted stored password is unanswered until its automatic sign-in ends")
    func aPostIsUnansweredUntilItsSignInEnds() async {
        let during = await SchoolPasswordPosts.postingStoredPassword(for: testSignIn) {
            SchoolPasswordPosts.noteStoredPasswordPosted()
            return SchoolPasswordPosts.sentStoredPasswordPosts.isUnanswered
        }

        #expect(during)
        #expect(!SchoolPasswordPosts.sentStoredPasswordPosts.isUnanswered)
    }

    enum LostAnswer: String, CaseIterable, CustomTestStringConvertible {
        case busy = "429", forbidden = "403", down = "503", busyForm = "429 with the form", timedOut, connectionLost, undecodable,
             undecodableContent, pausedAfterARedirect

        var testDescription: String { rawValue }

        var answer: SSOServerStub.Answer {
            switch self {
            case .busy: .page(Pages.maintenance, status: 429)
            case .busyForm: .page(Pages.ssoam2LoginRejected, status: 429)
            case .forbidden: .page(Pages.maintenance, status: 403)
            case .down: .page(Pages.maintenance, status: 503)
            case .timedOut: .failure(.timedOut)
            case .connectionLost: .failure(.networkConnectionLost)
            case .undecodable: .failure(.cannotDecodeRawData)
            case .undecodableContent: .failure(.cannotDecodeContentData)
            case .pausedAfterARedirect: .follow(to: Self.redirectedURL)
            }
        }

        static let redirectedURL = URL(string: "https://ssoam2.ntust.edu.tw/paused")!
    }

    @Test("after a password POST with no answer to it, the school's other sign-ins post nothing for five minutes, a relaunch included, and nobody is asked to sign in",
          arguments: LostAnswer.allCases)
    func aLostAnswerKeepsTheNextPostsBack(lost: LostAnswer) async {
        let service = Self.serviceURL()
        SSOServerStub.reset()
        for _ in 0..<6 { Self.enqueueSignInForm(for: service) }
        for _ in 0..<2 {
            SSOServerStub.enqueue(lost.answer, for: Self.postURL)
            SSOServerStub.enqueue(.failure(.resourceUnavailable), for: LostAnswer.redirectedURL)
        }
        let log = HarvestLog()
        await withRefusals(0) {
            func signIn(after seconds: TimeInterval) async -> Result<Bool, Error> {
                await Self.result {
                    try await SSOLoginService.ensureServiceLogin(
                        session: SSOServerStub.session(), serviceURL: service, studentId: "B00000000", password: "unused",
                        for: testSignIn, now: { Self.now.addingTimeInterval(seconds) }
                    )
                }
            }
            _ = await signIn(after: 0)
            #expect(posts.count == 1)

            guard case .failure(SSOLoginError.signInWaiting) = await signIn(after: 299) else {
                Issue.record("expected signInWaiting")
                return
            }
            let renewal = tokenService(log: log, failure: nil, now: { Self.now.addingTimeInterval(299) })
            await #expect(throws: MoodleWebserviceError.signInWaiting) { try await renewal.refreshTokenIfNeeded() }
            #expect(posts.count == 1)
            #expect(SchoolPasswordPosts.storedPasswordRefusals.count == 0)
            #expect(SchoolPasswordPosts.storedPasswordRetryAt(now: Self.now) == nil)
            #expect(Defaults[.ntustStoredPasswordUnansweredAt] == Self.now)

            _ = await signIn(after: 300)
            #expect(posts.count == 2)
        }
        #expect(await log.calls == 0)
    }

    @Test("a renewal whose password POST got no answer keeps the next one back")
    func aRenewalsLostAnswerKeepsTheNextBack() async {
        SSOServerStub.reset()
        SSOServerStub.enqueue(.failure(.networkConnectionLost), for: Self.postURL)
        let log = HarvestLog()
        let renewal = pageWalk(log: log, from: Pages.ssoam2Login, at: Self.loginURL)
        await withRefusals(0) {
            _ = await Self.result { try await renewal.refreshTokenIfNeeded() }
            await #expect(throws: MoodleWebserviceError.signInWaiting) { try await renewal.refreshTokenIfNeeded() }
        }
        #expect(posts.count == 1)
        #expect(await log.calls == 1)
    }

    @Test("a password POST the school sends on to a service that is down signs in when the session is live")
    func aServiceDownAfterThePasswordWasTakenIsASignIn() async {
        let service = Self.serviceURL()
        let down = Self.serviceURL()
        let outcome = await signIn(service) {
            Self.enqueueSignInForm(for: service)
            Self.enqueueSignInForm(for: service)
            SSOServerStub.enqueue(.follow(to: down), for: Self.postURL)
            SSOServerStub.enqueue(.page(Pages.maintenance, status: 503), for: down)
            SSOServerStub.enqueue(.redirect(to: "/Home/Index"), for: Self.probeURL)
        }
        guard case .success(true) = outcome.result else {
            Issue.record("expected a sign-in, got \(outcome.result)")
            return
        }
        #expect(posts.count == 1)
    }

    @Test("a read given up while its password is on the way leaves the sign-in to end, so the next one posts none")
    func aReadGivenUpDuringThePost() async {
        let service = Self.serviceURL()
        let read = OSAllocatedUnfairLock<Task<Bool, any Error>?>(initialState: nil)
        SSOServerStub.reset()
        Self.enqueueSignInForm(for: service)
        Self.enqueueSignInForm(for: service)
        SSOServerStub.enqueue(.page("<html></html>"), for: service)
        SSOServerStub.enqueue(.redirect(to: "/Home/Index"), for: Self.probeURL)
        let (post, home) = (Self.postURL, service)
        SSOServerStub.respond { request in
            guard request.url == post else { return nil }
            read.withLock { $0 }?.cancel()
            return .follow(to: home)
        }
        await withRefusals(0) {
            let signingIn = Task {
                try await SSOLoginService.ensureServiceLogin(
                    session: SSOServerStub.session(), serviceURL: service, studentId: "B00000000", password: "unused",
                    for: testSignIn, now: { Self.now }, logFailure: { _ in }
                )
            }
            read.withLock { $0 = signingIn }
            let outcome = await signingIn.result
            #expect((try? outcome.get()) == true)
            #expect(signingIn.isCancelled)
            #expect(posts.count == 1)
            #expect(Defaults[.ssoLoginTimestamp] != nil)
            #expect(!SchoolPasswordPosts.storedPasswordPostMustWait(now: Self.now))
        }
    }

    @Test("a service that fails after the school took the password keeps no post back", arguments: [true, false])
    func aFailureAfterThePasswordWasTakenKeepsNothingBack(isRedirect: Bool) async {
        SSOServerStub.reset()
        let handOver = """
        <form method="post" action="https://moodle2.ntust.edu.tw/auth/oidc/">
        <input type="hidden" name="code" value="c"><input type="hidden" name="state" value="s"><input type="hidden" name="iss" value="i">
        </form>
        """
        let service = isRedirect ? Self.serviceURL() : URL(string: "https://moodle2.ntust.edu.tw/auth/oidc/")!
        SSOServerStub.enqueue(isRedirect ? .follow(to: service) : .page(handOver), for: Self.postURL)
        SSOServerStub.enqueue(.failure(.timedOut), for: service)
        let renewal = pageWalk(log: HarvestLog(), from: Pages.ssoam2Login, at: Self.loginURL)
        await withRefusals(0) {
            _ = await Self.result { try await renewal.refreshTokenIfNeeded() }
            #expect(posts.filter { $0.url == Self.postURL }.count == 1)
            #expect(!SchoolPasswordPosts.storedPasswordPostMustWait())
        }
    }

    @Test("a typed sign-in's post during an automatic one that fails keeps nothing back", .timeLimit(.minutes(5)))
    func aTypedPostDuringAnAutomaticSignInIsNotItsOwn() async {
        await withRefusals(0) {
            await #expect(throws: URLError.self) {
                try await SchoolPasswordPosts.postingStoredPassword(for: testSignIn) {
                    await Task.detached { SchoolPasswordPosts.noteStoredPasswordPosted() }.value
                    throw URLError(.timedOut)
                }
            }
            #expect(!SchoolPasswordPosts.storedPasswordPostMustWait())
        }
    }

    @Test("a failure that sent no password, or that is the school's answer to it, keeps nothing back", arguments: [
        URLError(.notConnectedToInternet), URLError(.cannotFindHost), URLError(.cannotConnectToHost), URLError(.cancelled),
        CancellationError(), SSOLoginError.interactiveLoginRequired, SSOLoginError.signInNotAccepted,
        SSOLoginError.networkError(URLError(.dnsLookupFailed)), MoodleWebserviceError.ssoLoginRejected(reason: nil),
        MoodleWebserviceError.network(URLError(.cannotConnectToHost)),
    ] as [any Error])
    func failuresThatKeepNothingBack(error: any Error) {
        #expect(!SchoolPasswordPosts.leavesUnanswered(error))
    }

    @Test("an automatic sign-in that failed counts as such only once it posted the password", arguments: [true, false])
    func failedPosts(isPosted: Bool) async {
        await withExclusiveRealDefaults {
            let before = SchoolPasswordPosts.sentStoredPasswordPosts.failed
            defer { Defaults[.ntustStoredPasswordUnansweredAt, for: testSignIn] = nil }

            await #expect(throws: URLError.self) {
                try await SchoolPasswordPosts.postingStoredPassword(for: testSignIn) {
                    if isPosted { SchoolPasswordPosts.noteStoredPasswordPosted() }
                    throw URLError(.networkConnectionLost)
                }
            }

            #expect(SchoolPasswordPosts.sentStoredPasswordPosts.failed == before + (isPosted ? 1 : 0))
            #expect(SchoolPasswordPosts.storedPasswordPostMustWait() == isPosted)
        }
    }
}
