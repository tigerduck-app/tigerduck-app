import Foundation
import os
import TigerDuckCore

enum WatchLibraryServiceError: LocalizedError {
    case credentialsNotFound
    case loginFailed(String)
    case qrGenerationFailed(String)
    case phoneAskedInVain
    case networkError(Error)
    case offline
    case pinMismatch

    var errorDescription: String? { message(in: AppLanguage(tag: nil)) }

    /// An error from outside this enum keeps the system's text, in the Watch's own language.
    static func message(for error: Error, in language: AppLanguage) -> String {
        (error as? Self)?.message(in: language) ?? error.localizedDescription
    }

    func message(in language: AppLanguage) -> String {
        switch self {
        case .offline:
            return language.string("error_network_unavailable")
        case .pinMismatch:
            return language.string("watch_open_phone_to_sync")
        case .credentialsNotFound:
            return language.string("library_sign_in_qr_prompt")
        case .loginFailed(let m):
            return language.format("error_library_sign_in_failed_format", m)
        case .qrGenerationFailed, .phoneAskedInVain:
            return language.string("library_qr_generate_failed")
        case .networkError(let e):
            return language.format("error_network_format", e.localizedDescription)
        }
    }
}

enum WatchLibraryService {
    private static let baseURL = "https://api.lib.ntust.edu.tw/v1"
    private static let logger = WatchAppLogger.wc

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        return URLSession(
            configuration: config,
            delegate: TLSPinningDelegate.shared,
            delegateQueue: nil,
        )
    }()

    private static func validateHTTP(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else {
            throw WatchLibraryServiceError.networkError(URLError(.badServerResponse))
        }
        guard (200..<300).contains(http.statusCode) else {
            let underlying = URLError(
                .badServerResponse,
                userInfo: [
                    NSLocalizedDescriptionKey: "HTTP \(http.statusCode)",
                    "statusCode": http.statusCode,
                ]
            )
            throw WatchLibraryServiceError.networkError(underlying)
        }
    }

    @MainActor
    static var isTokenValid: Bool {
        guard let (_, expiryMs) = WatchLibraryCredentialsStore.shared.loadToken() else {
            return false
        }
        let safeNowMs = Int64(Date().timeIntervalSince1970 * 1000) + 60_000
        return safeNowMs < expiryMs
    }

    @MainActor static var unansweredPost: (at: Date, account: [String], error: any Error)?
    @MainActor private static var pendingSignIn: (account: [String], task: Task<String, Error>)?

    @MainActor
    static func notePhoneAskedInVain() {
        guard let creds = WatchLibraryCredentialsStore.shared.loadCredentialsRespectingTTL() else { return }
        let account = [creds.username, creds.password]
        if pauseError(for: account) == nil { unansweredPost = (Date(), account, WatchLibraryServiceError.phoneAskedInVain) }
    }

    @MainActor
    private static func pauseError(for account: [String]) -> (any Error)? {
        guard let post = unansweredPost, post.account == account,
              CredentialPost.unansweredPauseLasts(since: post.at, now: Date()) else { return nil }
        return post.error
    }

    @MainActor
    static func ensureToken(send: @escaping Send = sendOnPinnedSession) async throws -> String {
        guard let creds = WatchLibraryCredentialsStore.shared.loadCredentialsRespectingTTL() else {
            throw WatchLibraryServiceError.credentialsNotFound
        }

        if let (token, _) = WatchLibraryCredentialsStore.shared.loadToken(), isTokenValid {
            return token
        }

        let account = [creds.username, creds.password]
        if let pending = pendingSignIn, pending.account == account { return try await pending.task.value }
        if let error = pauseError(for: account) { throw error }
        let signIn = Task {
            let answer: LibraryLoginData
            do {
                answer = try await requestToken(username: creds.username, password: creds.password, send: send)
            } catch {
                if mayHaveArrived(error) { unansweredPost = (Date(), account, error) }
                throw error
            }
            let current = WatchLibraryCredentialsStore.shared.loadCredentialsRespectingTTL()
            guard let current, [current.username, current.password] == account else { return try await ensureToken(send: send) }
            WatchLibraryCredentialsStore.shared.storeToken(answer.token, expiryMs: answer.expirationTimeStamp)
            return answer.token
        }
        pendingSignIn = (account, signIn)
        defer { if pendingSignIn?.account == account { pendingSignIn = nil } }
        return try await signIn.value
    }

    private static func mayHaveArrived(_ error: any Error) -> Bool {
        switch error {
        case WatchLibraryServiceError.pinMismatch, is CancellationError: false
        case let error as URLError: CredentialPost.mayHaveArrived(error)
        default: true
        }
    }

    typealias Send = (URLRequest, (any URLSessionTaskDelegate)?) async throws -> (Data, URLResponse)

    #if DEBUG
    /// Unit tests set this to refuse a request before it reaches the session: on watchOS a session
    /// sends a request a `URLProtocol` stub answers anyway. A unit test host refuses from launch,
    /// before the test bundle loads, so the app's own start-up sends nothing; the app leaves it nil.
    nonisolated(unsafe) static var testGuard: (@Sendable (URLRequest) throws -> Void)? = {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil else { return nil }
        return { _ in throw URLError(.notConnectedToInternet) }
    }()
    #endif

    static func sendOnPinnedSession(
        _ request: URLRequest, _ delegate: (any URLSessionTaskDelegate)?
    ) async throws -> (Data, URLResponse) {
        #if DEBUG
        try testGuard?(request)
        #endif
        do {
            return try await session.data(for: request, delegate: delegate)
        } catch {
            throw pinMismatchOr(error, host: request.url?.host)
        }
    }

    /// The Watch shows no prompt; a refused chain asks the user to open the phone, which can
    /// accept it or fetch new pins and send them over. A refused challenge ends the request as
    /// cancelled, so an offline or timed-out request keeps its own error.
    static func pinMismatchOr(_ error: Error, host: String?, engine: TLSPinEngine = .shared) -> Error {
        guard let host, (error as? URLError)?.code == .cancelled, engine.isRefusing(host: host) else { return error }
        return WatchLibraryServiceError.pinMismatch
    }

    @MainActor
    static func generateQRCode() async throws -> String {
        try await requestQRCode(token: try await ensureToken())
    }

    static func requestQRCode(token: String, send: Send = sendOnPinnedSession) async throws -> String {
        let url = URL(string: "\(baseURL)/virtual-code/generate")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(LibraryQRRequest(token: token))

        let (data, urlResponse) = try await send(request, CredentialPostDelegate())
        try validateHTTP(urlResponse)
        let response = try JSONDecoder().decode(LibraryQRResponse.self, from: data)

        if let apiError = response.error, apiError.code != 0 {
            logger.error("QR generation failed: \(apiError.message, privacy: .private)")
            throw WatchLibraryServiceError.qrGenerationFailed(apiError.message)
        }
        guard let payload = response.data else {
            throw WatchLibraryServiceError.qrGenerationFailed("missing data")
        }
        return payload
    }

    static func requestToken(
        username: String, password: String, send: Send = sendOnPinnedSession
    ) async throws -> LibraryLoginData {
        let url = URL(string: "\(baseURL)/passport/login")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            LibraryLoginRequest(username: username, password: password)
        )

        let (data, urlResponse) = try await send(request, CredentialPostDelegate())
        try validateHTTP(urlResponse)
        let response = try JSONDecoder().decode(LibraryLoginResponse.self, from: data)

        if let apiError = response.error, apiError.code != 0 {
            logger.error("login failed: \(apiError.message, privacy: .private)")
            throw WatchLibraryServiceError.loginFailed(apiError.message)
        }
        guard let loginData = response.data else {
            throw WatchLibraryServiceError.loginFailed("missing data")
        }
        return loginData
    }
}
