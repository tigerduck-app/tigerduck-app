import Foundation
import Testing
@testable import TigerDuck

extension SSOServiceLoginTests {
    /// The redirects of the POST that end it: a 307 or a 308 would send the form, password and all,
    /// to its `Location`, and a GET is followed only over HTTPS.
    nonisolated static let refusedRedirects: [(Int, String)] = [
        (307, "https://elsewhere.stub.invalid/account/login"),
        (308, "https://elsewhere.stub.invalid/account/login"),
        (302, "http://ssoam2.ntust.edu.tw/connect/authorize/callback?client_id=stub"),
    ]

    nonisolated static let refusedActions = [
        "https://elsewhere.stub.invalid/account/login",
        "http://ssoam2.ntust.edu.tw/account/login",
    ]

    nonisolated static let authorizeCallback = URL(
        string: "https://ssoam2.ntust.edu.tw/connect/authorize/callback?client_id=stub"
    )!

    static func signInForm(postingTo action: String) throws -> String {
        let fixture = #"action="/account/login?ReturnUrl=%2Fconnect%2Fauthorize%2Fcallback""#
        try #require(Pages.ssoam2Login.contains(fixture))
        return Pages.ssoam2Login.replacingOccurrences(of: fixture, with: "action=\"\(action)\"")
    }

    private func requests(to url: URL) -> [SSOServerStub.Request] {
        SSOServerStub.requests.filter { $0.url == url }
    }

    @Test(
        "a sign-in whose password POST meets a redirect it may not follow ends there",
        arguments: refusedRedirects
    )
    func signInStopsAtARefusedRedirect(status: Int, location: String) async throws {
        let service = Self.serviceURL()
        let target = try #require(URL(string: location))
        let outcome = await signIn(service) {
            Self.enqueueSignInForm(for: service)
            Self.enqueueSignInForm(for: service)
            SSOServerStub.enqueue(.redirect(status, to: target, body: Pages.ssoam2Login), for: Self.postURL)
        }
        #expect(requests(to: target).isEmpty)
        #expect(posts.map(\.url) == [Self.postURL])
        guard case .failure(SSOLoginError.invalidResponse) = outcome.result else {
            Issue.record("expected invalidResponse, got \(outcome.result)")
            return
        }
        #expect(outcome.refusals.count == 0)
    }

    @Test("a sign-in whose password POST is redirected as a GET over HTTPS signs in", arguments: [301, 302, 303])
    func signInFollowsARedirectAsAGet(status: Int) async {
        let service = Self.serviceURL()
        let outcome = await signIn(service) {
            Self.enqueueSignInForm(for: service)
            Self.enqueueSignInForm(for: service)
            SSOServerStub.enqueue(.redirect(status, to: Self.authorizeCallback), for: Self.postURL)
            SSOServerStub.enqueue(.page(Self.servicePage), for: Self.authorizeCallback)
            SSOServerStub.enqueue(.redirect(to: "/Home/Index"), for: Self.probeURL)
        }
        guard case .success(true) = outcome.result else {
            Issue.record("expected a sign-in, got \(outcome.result)")
            return
        }
        #expect(posts.map(\.url) == [Self.postURL])
        #expect(requests(to: Self.authorizeCallback).map(\.method) == ["GET"])
        #expect(requests(to: Self.authorizeCallback).map(\.body) == [""])
    }

    @Test("a sign-in posts no password to a form action off ssoam2 or over plain HTTP", arguments: refusedActions)
    func signInPostsNoPasswordOffTheSignInHost(action: String) async throws {
        let service = Self.serviceURL()
        let page = try Self.signInForm(postingTo: action)
        let outcome = await signIn(service) {
            for _ in 0..<2 {
                SSOServerStub.enqueue(.follow(to: Self.loginURL), for: service)
                SSOServerStub.enqueue(.page(page), for: Self.loginURL)
            }
        }
        #expect(posts.isEmpty)
        guard case .failure(SSOLoginError.invalidResponse) = outcome.result else {
            Issue.record("expected invalidResponse, got \(outcome.result)")
            return
        }
        #expect(outcome.refusals.count == 0)
    }

    private func renewal(from page: String) async -> (Result<String, Error>, refusals: Int, harvests: Int) {
        let log = HarvestLog()
        let renewal = pageWalk(log: log, from: page, at: Self.loginURL)
        let (outcome, refusals) = await withRefusals(0) { () async -> (Result<String, Error>, Int) in
            let outcome = await Self.result { try await renewal.refreshTokenIfNeeded() }
            if case .failure = outcome { _ = try? await renewal.refreshTokenIfNeeded() }
            return (outcome, SchoolPasswordPosts.storedPasswordRefusals.count)
        }
        return (outcome, refusals, await log.calls)
    }

    @Test(
        "a renewal whose password POST meets a redirect it may not follow ends there",
        arguments: refusedRedirects
    )
    func renewalStopsAtARefusedRedirect(status: Int, location: String) async throws {
        let target = try #require(URL(string: location))
        SSOServerStub.reset()
        SSOServerStub.enqueue(.redirect(status, to: target), for: Self.postURL)
        let (outcome, refusals, harvests) = await renewal(from: Pages.ssoam2Login)
        #expect(requests(to: target).isEmpty)
        #expect(posts.map(\.url) == [Self.postURL])
        guard case .failure(MoodleWebserviceError.httpStatus(code: status)) = outcome else {
            Issue.record("expected httpStatus(\(status)), got \(outcome)")
            return
        }
        #expect(refusals == 0)
        #expect(harvests == 1)
    }

    @Test("a renewal whose password POST is redirected as a GET over HTTPS gets the token", arguments: [301, 302, 303])
    func renewalFollowsARedirectAsAGet(status: Int) async {
        let triple = Data("signature:::followed-token:::private-token".utf8).base64EncodedString()
        SSOServerStub.reset()
        SSOServerStub.enqueue(.redirect(status, to: Self.authorizeCallback), for: Self.postURL)
        SSOServerStub.enqueue(
            .page(#"<script>window.location = "moodlemobile://token=\#(triple)";</script>"#),
            for: Self.authorizeCallback
        )
        let (outcome, _, _) = await renewal(from: Pages.ssoam2Login)
        guard case .success("followed-token") = outcome else {
            Issue.record("expected the token, got \(outcome)")
            return
        }
        #expect(posts.map(\.url) == [Self.postURL])
        #expect(requests(to: Self.authorizeCallback).map(\.method) == ["GET"])
        #expect(requests(to: Self.authorizeCallback).map(\.body) == [""])
    }

    @Test("a password refused with a redirect to the sign-in form is posted once and counted")
    func refusalRedirectedToTheFormIsCounted() async throws {
        let root = try #require(URL(string: "https://ssoam2.ntust.edu.tw/"))
        SSOServerStub.reset()
        SSOServerStub.enqueue(.redirect(302, to: root), for: Self.postURL)
        SSOServerStub.enqueue(.page(Pages.ssoam2LoginRejected), for: root)
        let (outcome, refusals, _) = await renewal(from: Pages.ssoam2Login)
        guard case .failure(MoodleWebserviceError.ssoLoginRejected(let reason)) = outcome else {
            Issue.record("expected ssoLoginRejected, got \(outcome)")
            return
        }
        #expect(reason == Pages.ssoam2WrongPassword)
        #expect(refusals == 1)
        #expect(requests(to: Self.postURL).count == 1)
    }

    @Test("the sign-in form coming back after the school passed the password on gets no second post")
    func formAfterTheBridgeGetsNoSecondPost() async throws {
        let bridge = try #require(URL(string: "https://moodle2.ntust.edu.tw/auth/oidc/"))
        SSOServerStub.reset()
        SSOServerStub.enqueue(.page("""
            <html><body><form method="post" action="\(bridge.absoluteString)">
            <input type="hidden" name="code" value="stub-code"><input type="hidden" name="state" value="stub">
            <input type="hidden" name="iss" value="https://ssoam2.ntust.edu.tw">
            </form></body></html>
            """), for: Self.postURL)
        SSOServerStub.enqueue(.redirect(302, to: Self.loginURL), for: bridge)
        SSOServerStub.enqueue(.page(Pages.ssoam2Login), for: Self.loginURL)
        let (outcome, refusals, _) = await renewal(from: Pages.ssoam2Login)
        #expect(requests(to: bridge).map(\.method) == ["POST"])
        guard case .failure(MoodleWebserviceError.malformedResponse) = outcome else {
            Issue.record("expected malformedResponse, got \(outcome)")
            return
        }
        #expect(refusals == 0)
        #expect(requests(to: Self.postURL).count == 1)
    }

    @Test("a renewal posts no password to a form action off ssoam2 or over plain HTTP", arguments: refusedActions)
    func renewalPostsNoPasswordOffTheSignInHost(action: String) async throws {
        let page = try Self.signInForm(postingTo: action)
        SSOServerStub.reset()
        let (outcome, refusals, harvests) = await renewal(from: page)
        #expect(SSOServerStub.requests.isEmpty)
        guard case .failure(MoodleWebserviceError.malformedResponse) = outcome else {
            Issue.record("expected malformedResponse, got \(outcome)")
            return
        }
        #expect(refusals == 0)
        #expect(harvests == 1)
    }

    static func bridgeForm(postingTo action: String) -> String {
        """
        <html><body><form method="post" action="\(action)">
        <input type="hidden" name="id_token" value="stub-token"><input type="hidden" name="state" value="stub">
        </form></body></html>
        """
    }

    nonisolated static let refusedBridgeActions = [
        "https://elsewhere.stub.invalid/signin-oidc",
        "http://courseselection.ntust.edu.tw/signin-oidc",
    ]

    @Test("a sign-in posts no token to a form off the school's hosts or over plain HTTP", arguments: refusedBridgeActions)
    func signInPostsNoTokenOffTheSchool(action: String) async throws {
        let service = Self.serviceURL()
        let target = try #require(URL(string: action))
        let outcome = await signIn(service) {
            Self.enqueueSignInForm(for: service)
            Self.enqueueSignInForm(for: service)
            SSOServerStub.enqueue(.redirect(302, to: Self.authorizeCallback), for: Self.postURL)
            SSOServerStub.enqueue(.page(Self.bridgeForm(postingTo: action)), for: Self.authorizeCallback)
        }
        #expect(requests(to: target).isEmpty)
        guard case .failure(SSOLoginError.invalidResponse) = outcome.result else {
            Issue.record("expected invalidResponse, got \(outcome.result)")
            return
        }
        #expect(outcome.refusals.count == 0)
    }

    @Test("a sign-in whose form passing it on meets a 307 or a 308 ends there", arguments: [307, 308])
    func signInStopsAtABridgeRedirect(status: Int) async throws {
        let service = Self.serviceURL()
        let target = try #require(URL(string: "https://courseselection.ntust.edu.tw/signin-oidc"))
        let elsewhere = try #require(URL(string: "https://elsewhere.stub.invalid/signin-oidc"))
        var stopped = SSOServerStub.Answer.redirect(status, to: elsewhere)
        stopped.rawBody = Data([0xA4, 0xA4, 0xFF])
        let outcome = await signIn(service) {
            Self.enqueueSignInForm(for: service)
            Self.enqueueSignInForm(for: service)
            SSOServerStub.enqueue(.redirect(302, to: Self.authorizeCallback), for: Self.postURL)
            SSOServerStub.enqueue(.page(Self.bridgeForm(postingTo: target.absoluteString)), for: Self.authorizeCallback)
            SSOServerStub.enqueue(stopped, for: target)
            SSOServerStub.enqueue(.redirect(to: "/Home/Index"), for: Self.probeURL)
        }
        #expect(requests(to: target).map(\.method) == ["POST"])
        #expect(requests(to: elsewhere).isEmpty)
        guard case .failure(SSOLoginError.invalidResponse) = outcome.result else {
            Issue.record("expected invalidResponse, got \(outcome.result)")
            return
        }
    }

    @Test("a renewal posts no Moodle code over plain HTTP, and pauses without a refusal")
    func renewalPostsNoCodeOverPlainHTTP() async throws {
        let target = try #require(URL(string: "http://moodle2.ntust.edu.tw/auth/oidc/"))
        SSOServerStub.reset()
        SSOServerStub.enqueue(.page("""
            <html><body><form method="post" action="\(target.absoluteString)">
            <input type="hidden" name="code" value="stub-code"><input type="hidden" name="state" value="stub">
            <input type="hidden" name="iss" value="https://ssoam2.ntust.edu.tw">
            </form></body></html>
            """), for: Self.postURL)
        let (outcome, refusals, harvests) = await renewal(from: Pages.ssoam2Login)
        #expect(requests(to: target).isEmpty)
        guard case .failure(MoodleWebserviceError.malformedResponse) = outcome else {
            Issue.record("expected malformedResponse, got \(outcome)")
            return
        }
        #expect(refusals == 0)
        #expect(harvests == 1)
    }

    @Test("a renewal whose Moodle code POST meets a 307 or a 308 ends there", arguments: [307, 308])
    func renewalStopsAtABridgeRedirect(status: Int) async throws {
        let target = try #require(URL(string: "https://moodle2.ntust.edu.tw/auth/oidc/"))
        let elsewhere = try #require(URL(string: "https://elsewhere.stub.invalid/auth/oidc/"))
        SSOServerStub.reset()
        SSOServerStub.enqueue(.page("""
            <html><body><form method="post" action="\(target.absoluteString)">
            <input type="hidden" name="code" value="stub-code"><input type="hidden" name="state" value="stub">
            <input type="hidden" name="iss" value="https://ssoam2.ntust.edu.tw">
            </form></body></html>
            """), for: Self.postURL)
        SSOServerStub.enqueue(.redirect(status, to: elsewhere), for: target)
        let (outcome, refusals, _) = await renewal(from: Pages.ssoam2Login)
        #expect(requests(to: target).map(\.method) == ["POST"])
        #expect(requests(to: elsewhere).isEmpty)
        guard case .failure(MoodleWebserviceError.httpStatus(code: status)) = outcome else {
            Issue.record("expected httpStatus(\(status)), got \(outcome)")
            return
        }
        #expect(refusals == 0)
    }

    @Test("the library sign-in stops at a 307 or a 308 rather than send the password on", arguments: [307, 308])
    func librarySignInStopsAtARedirect(status: Int) async throws {
        let login = try #require(URL(string: "https://api.lib.ntust.edu.tw/v1/passport/login"))
        let elsewhere = try #require(URL(string: "https://elsewhere.stub.invalid/passport/login"))
        SSOServerStub.reset()
        SSOServerStub.enqueue(.redirect(status, to: elsewhere), for: login)
        await #expect(throws: (any Error).self) {
            try await LibraryRequests.requestToken(username: "B00000000", password: "unused", session: SSOServerStub.session())
        }
        #expect(requests(to: login).map(\.method) == ["POST"])
        #expect(requests(to: elsewhere).isEmpty)
    }

    @Test("the backend sign-in stops at a 307 or a 308 rather than send the Moodle token on", arguments: [307, 308])
    func backendSignInStopsAtARedirect(status: Int) async throws {
        let base = try #require(URL(string: "https://backend.stub.invalid/v4"))
        let elsewhere = try #require(URL(string: "https://elsewhere.stub.invalid/v4/auth/login"))
        SSOServerStub.reset()
        SSOServerStub.enqueue(.redirect(status, to: elsewhere), for: base.appendingPathComponent("auth/login"))
        let manager = AuthTokenManager(
            baseURLProvider: { base }, deviceUUID: { "test-device" }, session: SSOServerStub.session(),
            tokens: .init(load: { _ in nil }, save: { _, _ in }, delete: { _ in }), beginBackgroundTask: { {} }
        )
        await #expect(throws: AuthTokenManager.AuthError.loginFailed) {
            _ = try await manager.login(
                studentId: "B00000000", moodleToken: "moodle-token", moodlePrivateToken: nil, platform: "ios", for: testSignIn
            )
        }
        #expect(requests(to: elsewhere).isEmpty)
    }

    @Test("a library QR code request stops at a 307 or a 308 rather than send the library token on", arguments: [307, 308])
    func libraryCodeRequestStopsAtARedirect(status: Int) async throws {
        let generate = try #require(URL(string: "https://api.lib.ntust.edu.tw/v1/virtual-code/generate"))
        let elsewhere = try #require(URL(string: "https://elsewhere.stub.invalid/virtual-code/generate"))
        SSOServerStub.reset()
        SSOServerStub.enqueue(.redirect(status, to: elsewhere), for: generate)
        await #expect(throws: (any Error).self) {
            try await LibraryRequests.requestQRCode(token: "library-token", session: SSOServerStub.session())
        }
        #expect(requests(to: generate).map(\.method) == ["POST"])
        #expect(requests(to: elsewhere).isEmpty)
    }

    @Test("a Moodle web service call stops at a 307 or a 308 rather than send its parameters on", arguments: [307, 308])
    func moodleCallStopsAtARedirect(status: Int) async throws {
        struct Answer: Decodable, Sendable {}
        let site = try #require(URL(string: "https://moodle.stub.invalid"))
        let endpoint = try #require(URL(string: "https://moodle.stub.invalid/webservice/rest/server.php"
            + "?moodlewsrestformat=json&wsfunction=tool_mobile_get_autologin_key"))
        let elsewhere = try #require(URL(string: "https://elsewhere.stub.invalid/webservice/rest/server.php"))
        SSOServerStub.reset()
        SSOServerStub.enqueue(.redirect(status, to: elsewhere), for: endpoint)
        await #expect(throws: (any Error).self) {
            _ = try await MoodleWebserviceClient.call(
                "tool_mobile_get_autologin_key", params: [("privatetoken", "stub-private-token")],
                token: "stub-token", as: Answer.self, session: SSOServerStub.session(), siteURL: site
            )
        }
        #expect(requests(to: endpoint).map(\.method) == ["POST"])
        #expect(requests(to: elsewhere).isEmpty)
    }

    @Test("a Moodle file download without the access key stops at a 307 or a 308 rather than send the token on",
          arguments: [307, 308])
    func moodleFileDownloadStopsAtARedirect(status: Int) async throws {
        let site = try #require(URL(string: "https://moodle.stub.invalid"))
        let file = try #require(URL(string: "https://moodle.stub.invalid/pluginfile.php/31/mod_resource/content/2/a.pdf"))
        let download = try #require(URL(string: "https://moodle.stub.invalid/webservice/pluginfile.php/31/mod_resource/content/2/a.pdf"))
        let elsewhere = try #require(URL(string: "https://elsewhere.stub.invalid/a.pdf"))
        SSOServerStub.reset()
        SSOServerStub.enqueue(.redirect(status, to: elsewhere), for: download)
        let request = try #require(MoodleFileTransfer.downloadRequest(for: file, accessKey: nil, token: "stub-token", siteURL: site))
        await #expect(throws: (any Error).self) {
            _ = try await MoodleFileTransfer.fetch(
                request, mimeType: "application/pdf", expectedSize: 0, for: testSignIn, session: SSOServerStub.session(), siteURL: site
            ) { _ in }
        }
        #expect(requests(to: download).map { "\($0.method) \($0.body)" } == ["POST token=stub-token"])
        #expect(requests(to: elsewhere).isEmpty)
    }

    @Test("a backend refresh stops at a 307 or a 308 rather than send the refresh token on", arguments: [307, 308])
    func backendRefreshStopsAtARedirect(status: Int) async throws {
        let base = try #require(URL(string: "https://backend.stub.invalid/v4"))
        let refresh = base.appendingPathComponent("auth/refresh")
        let elsewhere = try #require(URL(string: "https://elsewhere.stub.invalid/v4/auth/refresh"))
        SSOServerStub.reset()
        SSOServerStub.enqueue(.redirect(status, to: elsewhere), for: refresh)
        let stored = [AuthTokenManager.refreshTokenKey: "R0", AuthTokenManager.expiresAtKey: "0"]
        let manager = AuthTokenManager(
            baseURLProvider: { base }, deviceUUID: { "test-device" }, session: SSOServerStub.session(),
            tokens: .init(load: { stored[$0] }, save: { _, _ in }, delete: { _ in }), beginBackgroundTask: { {} }
        )

        #expect(await manager.validAccessToken() == nil)

        #expect(requests(to: refresh).map(\.method) == ["POST"])
        #expect(requests(to: elsewhere).isEmpty)
    }
}
