import Foundation

/// The backend's three app routes for a TigerDuck Web sign-in, each a POST of `{"code"}` to
/// `/v4/web-pairings/` under the app's own session. The code goes in the body, never in the URL.
struct WebPairingClient: WebPairings {
    private let backend: BackendClient
    /// Whether a session is stored, so a header that cannot be had means no connection rather than
    /// no session.
    private let hasSession: () async -> Bool

    init(backend: BackendClient, hasSession: @escaping () async -> Bool) {
        self.backend = backend
        self.hasSession = hasSession
    }

    init(tokens: AuthTokenManager) {
        self.init(backend: BackendClient(auth: tokens.backendAuth), hasSession: { await tokens.isLoggedIn })
    }

    func inspect(_ code: WebLoginCode, for signIn: SignIn) async throws -> WebPairing {
        try await pairing(from: send("inspect", code, for: signIn))
    }

    func approve(_ code: WebLoginCode, for signIn: SignIn) async throws -> WebPairing {
        try await pairing(from: send("approve", code, for: signIn))
    }

    func deny(_ code: WebLoginCode, for signIn: SignIn) async throws {
        _ = try await send("deny", code, for: signIn)
    }

    private func pairing(from response: BackendResponse) throws -> WebPairing {
        do {
            return try response.decoded(WebPairing.self)
        } catch {
            throw WebPairingError.unreadable
        }
    }

    /// The request of one route under `signIn`, with the code in its body. The code is a credential, so a
    /// redirect never carries it on (`CredentialPostDelegate`).
    static func request(_ route: String, _ code: WebLoginCode, for signIn: SignIn) throws -> BackendRequest {
        var request = try BackendRequest("POST", "web-pairings", route).json(["code": code.value])
        request.postsCredentials = true
        return request.sent(for: signIn)
    }

    private func send(_ route: String, _ code: WebLoginCode, for signIn: SignIn) async throws -> BackendResponse {
        do {
            return try await backend.send(Self.request(route, code, for: signIn))
        } catch {
            throw await translated(error, for: signIn)
        }
    }

    /// A refused session has already signed in again once and been sent again by `BackendClient`.
    private func translated(_ error: any Error, for signIn: SignIn) async -> any Error {
        if AppLogger.isCancellation(error) { return CancellationError() }
        switch error {
        case PushAPIError.notSignedIn:
            guard signIn.isCurrent, !signIn.isDemo, await hasSession() else { return WebPairingError.notSignedIn }
            return WebPairingError.unreachable
        case PushAPIError.httpStatus(401, _, _):
            return WebPairingError.notSignedIn
        case PushAPIError.httpStatus(let status, let body, _):
            return WebPairingError.refused(status: status, code: BackendClient.errorCode(in: Data(body.utf8)))
        case is URLError:
            return WebPairingError.unreachable
        default:
            return WebPairingError.unreadable
        }
    }
}
