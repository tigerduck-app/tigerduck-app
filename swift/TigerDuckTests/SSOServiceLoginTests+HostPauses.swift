import Foundation
import Testing
@testable import TigerDuck

extension SSOServiceLoginTests {
    @Test("after a 429 a school session sends nothing more to that host, by a redirect neither, and says so at once", arguments: [false, true])
    func aPausedHostIsNotAsked(hasDelegate: Bool) async throws {
        let base = try #require(URL(string: "https://\(UUID().uuidString.lowercased()).stub.invalid/"))
        let other = try #require(URL(string: "https://\(UUID().uuidString.lowercased()).stub.invalid/"))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SSOServerStub.self]
        let session = SchoolSessions.pinned(configuration)
        SSOServerStub.reset()
        SSOServerStub.enqueue(.init(status: 429, headers: ["Retry-After": "600"], body: ""), for: base)
        SSOServerStub.enqueue(.page("ok"), for: other)
        SSOServerStub.enqueue(.follow(to: base), for: other)

        let delegate: (any URLSessionTaskDelegate)? = hasDelegate ? CredentialPostDelegate() : nil
        let (_, busy) = try await session.data(from: base, delegate: delegate)
        #expect((busy as? HTTPURLResponse)?.statusCode == 429)
        let (_, response) = try await session.data(from: other)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        for url in [base, other] {
            let error = await #expect(throws: URLError.self) { try await session.data(from: url, delegate: delegate) }
            #expect(error?.code == .resourceUnavailable)
            #expect(error.map { SchoolPasswordPosts.leavesUnanswered($0) } == false)
            #expect(error.map(TransientRetry.isTransient) == false)
        }
        #expect(SSOServerStub.requests.filter { $0.url == base }.count == 1)
        #expect(throws: SchoolServerError(status: 429)) { try SchoolServerError.check(busy) }
        #expect(!TransientRetry.isTransient(SchoolServerError(status: 429)))
    }

    @Test("only an answer tells that the sign-in lapsed: a 429, a 5xx and a lost connection fail the probe", arguments: [
        SSOServerStub.Answer(status: 429, headers: [:], body: ""), .init(status: 503, headers: [:], body: ""), .failure(.timedOut),
    ])
    func theProbeFails(answer: SSOServerStub.Answer) async {
        SSOServerStub.reset()
        SSOServerStub.enqueue(answer, for: URL(string: "https://ssoam2.ntust.edu.tw/")!)
        await #expect(throws: (any Error).self) {
            try await NTUSTSessionManager.shared.probeCookiesValid(using: SSOServerStub.session(), for: testSignIn)
        }
    }

    @Test("a sign-in page that does not open leaves the session that was there", arguments: [
        SSOServerStub.Answer(status: 429, headers: [:], body: ""), .init(status: 503, headers: [:], body: ""), .failure(.resourceUnavailable),
    ])
    func aFailedVisitKeepsTheSession(answer: SSOServerStub.Answer) async throws {
        let page = SchoolSignIn.ssoSignInPage
        let (session, jar) = try Self.liveSession()
        let outcome = await signIn(page, interactive: true, session: session) { SSOServerStub.enqueue(answer, for: page) }
        guard case .failure = outcome.result else {
            Issue.record("expected a failure, got \(outcome.result)")
            return
        }
        #expect(posts.isEmpty)
        #expect(jar.cookies?.map(\.value) == ["live"])
    }

    @Test("a sign-in page that does not open brings no session back to an account that signed out meanwhile")
    func aFailedVisitAfterSigningOut() async throws {
        let account = TestSignIn()
        let (session, jar) = try Self.liveSession()
        _ = await signIn(SchoolSignIn.ssoSignInPage, interactive: true, session: session, for: account.signIn) {
            SSOServerStub.respond { _ in
                account.signOut()
                return .failure(.cancelled)
            }
        }
        #expect(SSOServerStub.requests.count == 1)
        #expect(jar.cookies?.isEmpty == true)
    }

    private static func liveSession() throws -> (URLSession, HTTPCookieStorage) {
        let session = SSOServerStub.session()
        let jar = try #require(session.configuration.httpCookieStorage)
        jar.setCookie(try #require(HTTPCookie(properties: [
            .name: "AuthServer", .value: "live", .domain: ".ntust.edu.tw", .path: "/",
        ])))
        return (session, jar)
    }
}
