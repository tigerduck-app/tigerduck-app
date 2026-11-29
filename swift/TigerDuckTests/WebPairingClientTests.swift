import Foundation
import Testing
@testable import TigerDuck

/// The three pairing calls on the wire: a POST of `{"code"}` with the session, the code in the body
/// and never in the URL, each answer read as a pairing and each refusal as the backend's code. A
/// stub backend answers; nothing leaves the simulator.
@MainActor
struct WebPairingClientTests {
    private nonisolated static let answer = """
    {"confirmation_number": "0420",
     "client": {"browser": "Chrome", "os": "macOS", "city": "Taipei", "region": "Taipei City",
                "country": "TW", "network": "127.0.0.0/24", "latitude": 25.0, "longitude": 121.5},
     "created_at": "2026-11-29T08:00:00+00:00", "expires_at": "2026-11-29T08:02:00.123456+00:00",
     "expires_in": 118}
    """

    private let code = WebLoginCode(value: "aB3_-xYz09QwErTyUiOpAsDfGhJkLzXcVbNm1234567")
    private let base = SettingsAPIStub.uniqueBaseURL()

    private func client(
        header: String? = "Bearer access", signIns: SignInSeries = testSignIns, hasSession: Bool = true
    ) -> WebPairingClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        let base = base
        let backend = BackendClient(
            baseURL: { base }, session: URLSession(configuration: config), auth: .signedIn(in: signIns) { header }
        )
        return WebPairingClient(backend: backend, hasSession: { hasSession })
    }

    private func url(_ route: String) -> URL { base.appendingPathComponent("web-pairings/\(route)") }

    private func answer(_ route: String, _ status: Int, _ body: String = "") {
        SettingsAPIStub.enqueue(.init(statusCode: status, body: Data(body.utf8)), for: url(route))
    }

    private func refusal(_ status: Int, _ code: String) -> String {
        #"{"error": "\#(code)", "message": "refused"}"#
    }

    @Test("an answer gives the number, the browser, the place, the point and the times")
    func decodesAnAnswer() throws {
        let pairing = try BackendClient.decoder.decode(WebPairing.self, from: Data(Self.answer.utf8))
        #expect(pairing.confirmationNumber == "0420")
        #expect(pairing.client == WebClient(
            browser: "Chrome", os: "macOS", city: "Taipei", region: "Taipei City", country: "TW",
            latitude: 25.0, longitude: 121.5, network: "127.0.0.0/24"
        ))
        #expect(pairing.createdAt == Date(timeIntervalSince1970: 1_795_939_200))
        #expect(abs(try #require(pairing.expiresAt).timeIntervalSince1970 - 1_795_939_320.123) < 0.001)
        #expect(pairing.expiresIn == 118)
    }

    @Test("nulls, a point out of range and a time that does not read are left out")
    func lenient() throws {
        let pairing = try BackendClient.decoder.decode(WebPairing.self, from: Data("""
        {"confirmation_number": "0001",
         "client": {"browser": null, "os": " ", "city": null, "region": null, "country": null,
                    "network": null, "latitude": 91, "longitude": true},
         "created_at": "yesterday", "expires_at": null, "expires_in": "soon"}
        """.utf8))
        #expect(pairing.client == WebClient())
        #expect(pairing.createdAt == nil && pairing.expiresAt == nil && pairing.expiresIn == nil)

        let older = try BackendClient.decoder.decode(WebPairing.self, from: Data(#"{"confirmation_number": "1234"}"#.utf8))
        #expect(older.client == WebClient())
    }

    @Test("each route posts the code in its body, with the session, at the API the app speaks")
    func routes() async throws {
        answer("inspect", 200, Self.answer)
        answer("approve", 200, Self.answer)
        answer("deny", 204)
        let client = client()

        #expect(try await client.inspect(code, for: testSignIn).confirmationNumber == "0420")
        #expect(try await client.approve(code, for: testSignIn).confirmationNumber == "0420")
        try await client.deny(code, for: testSignIn)

        let sent = SettingsAPIStub.requests(under: base)
        #expect(sent.map { $0.url?.lastPathComponent } == ["inspect", "approve", "deny"])
        #expect(sent.allSatisfy { $0.url?.path.hasSuffix("/v4/web-pairings/\($0.url?.lastPathComponent ?? "")") == true })
        for request in sent {
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer access")
            let body = try #require(SettingsAPIStub.bodyData(from: request))
            #expect(try JSONSerialization.jsonObject(with: body) as? [String: String] == ["code": code.value])
            #expect(request.url?.absoluteString.contains(code.value) == false)
        }
    }

    @Test("no redirect carries the code on, as no credential POST's does")
    func refusesRedirects() throws {
        for route in ["inspect", "approve", "deny"] {
            #expect(try WebPairingClient.request(route, code, for: testSignIn).postsCredentials, "\(route)")
        }
    }

    @Test("a refusal carries the backend's status and code, and 429 its own", arguments: [
        (409, "pairing_expired"), (409, "pairing_used"), (409, "pairing_cancelled"), (409, "pairing_denied"),
        (404, "pairing_not_found"), (429, "rate_limited"), (400, "device_id_required"), (500, "internal_error"),
    ])
    func refusals(status: Int, error: String) async {
        answer("approve", status, refusal(status, error))
        await #expect(throws: WebPairingError.refused(status: status, code: error)) {
            try await client().approve(code, for: testSignIn)
        }
    }

    @Test("a refused session is not signed in")
    func refusedSession() async {
        answer("inspect", 401, refusal(401, "session_revoked"))
        await #expect(throws: WebPairingError.notSignedIn) { try await client().inspect(code, for: testSignIn) }
    }

    @Test("no connection is no connection")
    func offline() async {
        SettingsAPIStub.enqueue(.noReply, for: url("inspect"))
        await #expect(throws: WebPairingError.unreachable) { try await client().inspect(code, for: testSignIn) }
    }

    @Test("signed in with a stored session, a header that cannot be had now is no connection, not a sign-out")
    func noHeaderWithASession() async {
        await #expect(throws: WebPairingError.unreachable) {
            try await client(header: nil, hasSession: true).inspect(code, for: testSignIn)
        }
        await #expect(throws: WebPairingError.notSignedIn) {
            try await client(header: nil, hasSession: false).inspect(code, for: testSignIn)
        }
        #expect(SettingsAPIStub.requests(under: base).isEmpty)
    }

    @Test("nothing is sent under a sign-in that has ended, or as another account than the page's")
    func endedSignIn() async {
        let account = TestSignIn()
        let page = account.signIn
        account.signOut()
        await #expect(throws: WebPairingError.notSignedIn) {
            try await client(signIns: testSignIns).approve(code, for: page)
        }
        await #expect(throws: WebPairingError.self) {
            try await client(signIns: testSignIns).approve(code, for: TestSignIn().signIn)
        }
        #expect(SettingsAPIStub.requests(under: base).isEmpty)
    }

    @Test("an answer that is no pairing is refused")
    func unreadable() async {
        answer("inspect", 200, "<html>proxy</html>")
        answer("approve", 200, #"{"client": {}}"#)
        await #expect(throws: WebPairingError.unreadable) { try await client().inspect(code, for: testSignIn) }
        await #expect(throws: WebPairingError.unreadable) { try await client().approve(code, for: testSignIn) }
    }
}
