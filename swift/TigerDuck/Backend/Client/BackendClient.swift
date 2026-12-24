import Foundation
import os

nonisolated struct BackendRequest: Sendable {
    var method: String
    var segments: [String]
    var query: [URLQueryItem] = []
    var body: Data?
    var authenticated = true
    var sendsWithoutSession = false
    var returnedStatuses: Set<Int> = []
    var acceptsEveryStatus = false
    var headers: [String: String] = [:]
    var timeout: TimeInterval?
    var cachePolicy: URLRequest.CachePolicy?
    var postsCredentials = false
    var reportsVersion = false
    var baseURLOverride: URL?
    var signIn: SignIn?
    var conditional: ConditionalGet?

    init(_ method: String, _ path: String...) {
        self.method = method
        self.segments = path.flatMap { $0.split(separator: "/").map(String.init) }
    }

    init(_ method: String, segments: [String]) {
        self.method = method
        self.segments = segments
    }

    func sent(for signIn: SignIn) -> BackendRequest {
        var request = self
        request.signIn = signIn
        return request
    }

    func json(_ body: some Encodable, encoder: JSONEncoder = BackendClient.encoder) throws -> BackendRequest {
        var request = self
        do {
            request.body = try encoder.encode(body)
        } catch {
            throw PushAPIError.encodingFailed(error)
        }
        return request
    }
}

nonisolated struct BackendResponse: Sendable {
    let data: Data
    let http: HTTPURLResponse

    var status: Int { http.statusCode }

    func decoded<Response: Decodable>(_ type: Response.Type) throws -> Response {
        do {
            return try BackendClient.decoder.decode(type, from: data)
        } catch {
            throw PushAPIError.decodingFailed(error)
        }
    }

    func jsonObject() throws -> [String: Any] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PushAPIError.decodingFailed(NSError(domain: "BackendClient", code: -1))
        }
        return json
    }
}

/// The bearer token for a request with the sign-in it was issued for, and what a 401 does:
/// `recover` answers whether another token of that sign-in is ready for the one replay.
/// `BackendClient` sends a request only with a header of the sign-in it was built for, so a
/// request built for none is refused a header that names one.
nonisolated struct BackendAuth: Sendable {
    let header: @Sendable () async -> (value: String, signIn: SignIn?)?
    let recover: @Sendable (_ refused: String, _ code: String?, _ signIn: SignIn) async -> Bool

    /// A header that names no sign-in, for a client whose requests carry no account data.
    static func unbound(_ provider: @escaping @Sendable () async -> String?) -> BackendAuth {
        BackendAuth(header: { await provider().map { ($0, nil) } }, recover: { _, _, _ in false })
    }

    static let none = BackendAuth.unbound { nil }
}

nonisolated final class BackendClient: Sendable {
    static let apiVersion = "v4"

    let baseURL: @Sendable () -> URL
    private let session: URLSession
    private let auth: BackendAuth
    private let versionGate: APIVersionGate?
    private let editClock: @Sendable () -> EditTime
    private let isInBackground: @Sendable () async -> Bool
    typealias SendSpan = (edit: EditTime, start: EditTime, end: EditTime)
    typealias SendEndObserver = @Sendable (_ key: String, _ span: SendSpan, _ signIn: SignIn) -> Void
    private static let keptSpans = 32
    private let sendSpans = OSAllocatedUnfairLock<(signIn: SignIn?, byKey: [String: [SendSpan]])>(initialState: (nil, [:]))
    private let sendEndObservers = OSAllocatedUnfairLock<[SendEndObserver]>(initialState: [])
    private let keyLocks = OSAllocatedUnfairLock<[String: AsyncSerialLock]>(initialState: [:])
    private let logger = Logger(subsystem: "org.ntust.app.TigerDuck", category: "Backend.API")

    init(
        baseURL: @escaping @Sendable () -> URL = { PushServerConfig.resolveServerURL() },
        session: URLSession = BackendClient.session,
        auth: BackendAuth = .none,
        versionGate: APIVersionGate? = nil,
        editClock: @escaping @Sendable () -> EditTime = { EditTime.now() },
        isInBackground: @escaping @Sendable () async -> Bool = { await AppStateHeader.isInBackground }
    ) {
        self.baseURL = baseURL
        self.session = session
        self.auth = auth
        self.versionGate = versionGate
        self.editClock = editClock
        self.isInBackground = isInBackground
    }

    func hasAuthSession() async -> Bool {
        await auth.header() != nil
    }

    func send(_ request: BackendRequest) async throws -> BackendResponse {
        try await send(request, as: .first) { request }
    }

    func send<Response: Decodable>(_ request: BackendRequest, as type: Response.Type) async throws -> Response {
        try await send(request).decoded(type)
    }

    /// Sends a user's edit with its `age_ms`, measured once the request's token is in hand; the
    /// backend stamps the edit with the time it arrives less that age. A send waits for the earlier
    /// send of its `key`. An edit made after an earlier send of its key first went out ages from that
    /// send's end, answered or failed, so it lands after it whatever the two sends' network delays.
    /// The latest end, kept with a queued edit across a relaunch, of a send of its key made during.
    @TaskLocal static var ageFloor: EditTime?

    /// Called as each stamped send ends, with its key and span, so an edit queued meanwhile can keep
    /// the span's end past a relaunch.
    func observeSendEnds(_ observer: @escaping SendEndObserver) {
        sendEndObservers.withLock { $0.append(observer) }
    }

    static func floor(of edit: EditTime, raisedFrom floor: EditTime?, by span: SendSpan) -> EditTime? {
        guard span.edit != edit, span.start.seconds(until: edit) >= 0, (floor ?? edit).seconds(until: span.end) > 0 else {
            return nil
        }
        return span.end
    }

    func sendStamped(
        _ key: String, madeAt edit: EditTime, for signIn: SignIn,
        _ make: @Sendable (_ ageMs: Int64) throws -> BackendRequest
    ) async throws -> BackendResponse {
        let lock = keyLocks.withLock { locks in
            if let lock = locks[key] { return lock }
            let lock = AsyncSerialLock()
            locks[key] = lock
            return lock
        }
        await lock.acquire()
        do {
            let response = try await sendHolding(key, madeAt: edit, for: signIn, make)
            await lock.release()
            return response
        } catch {
            await lock.release()
            throw error
        }
    }

    private func sendHolding(
        _ key: String, madeAt edit: EditTime, for signIn: SignIn,
        _ make: @Sendable (_ ageMs: Int64) throws -> BackendRequest
    ) async throws -> BackendResponse {
        let spans = sendSpans.withLock { $0.signIn == signIn ? $0.byKey[key] ?? [] : [] }
        let floor = Self.ageFloor.flatMap { edit.seconds(until: $0) > 0 ? $0 : nil } ?? edit
        let origin = spans.filter { $0.edit != edit && $0.start.seconds(until: edit) >= 0 }
            .reduce(floor) { latest, span in latest.seconds(until: span.end) > 0 ? span.end : latest }
        var started: EditTime?
        // A send that failed with no answer may still have reached the backend, so it counts too.
        defer {
            if let started { remember(edit, startedAt: started, endedAt: editClock(), as: key, for: signIn) }
        }
        return try await send(try make(0), as: .first) {
            let now = editClock()
            if started == nil { started = now }
            return try make(origin.ageMilliseconds(at: now))
        }
    }

    private func remember(_ edit: EditTime, startedAt start: EditTime, endedAt end: EditTime, as key: String, for signIn: SignIn) {
        let span: SendSpan = (edit, start, end)
        sendSpans.withLock { state in
            if state.signIn != signIn { state = (signIn, [:]) }
            var spans = state.byKey[key] ?? []
            spans.removeAll { start.seconds(until: $0.start) >= 0 && $0.end.seconds(until: end) >= 0 }
            spans.append(span)
            state.byKey[key] = Array(spans.suffix(Self.keptSpans))
        }
        for observer in sendEndObservers.withLock({ $0 }) { observer(key, span, signIn) }
    }

    private enum Attempt {
        case first
        case replay(after401For: SignIn)

        func signIn(of request: BackendRequest) -> SignIn? {
            switch self {
            case .first: request.signIn
            case .replay(let signIn): signIn
            }
        }
    }

    private func send(
        _ shape: BackendRequest, as attempt: Attempt, building build: () throws -> BackendRequest
    ) async throws -> BackendResponse {
        let inBackground = await isInBackground()
        var authorization: String?
        var sent: String?
        var signIn: SignIn?
        if shape.signIn?.isCurrent == false { throw PushAPIError.notSignedIn }
        if shape.authenticated {
            if let header = await auth.header(), !header.value.isEmpty {
                if header.signIn != attempt.signIn(of: shape) { throw PushAPIError.notSignedIn }
                authorization = header.value
                sent = header.value.split(separator: " ").last.map(String.init)
                signIn = header.signIn
            } else if !shape.sendsWithoutSession {
                throw PushAPIError.notSignedIn
            }
        }
        let request = try build()
        var urlRequest = try makeURLRequest(request)
        if let authorization { urlRequest.setValue(authorization, forHTTPHeaderField: "Authorization") }
        if inBackground { urlRequest.setValue(AppStateHeader.background, forHTTPHeaderField: AppStateHeader.name) }
        let delegate = request.postsCredentials ? CredentialPostDelegate() : nil
        let sentAt = ContinuousClock.now
        let (data, response) = try await session.data(for: urlRequest, delegate: delegate)
        guard let http = response as? HTTPURLResponse else { throw PushAPIError.invalidResponse }
        if request.reportsVersion, (200..<300).contains(http.statusCode) { await gate.versionReportStored() }
        let answer = BackendResponse(data: data, http: http)
        if (200..<300).contains(http.statusCode) || request.acceptsEveryStatus { return answer }
        let code = Self.errorCode(in: data)
        if http.statusCode == 401, request.authenticated, case .first = attempt, let sent, let signIn,
           await auth.recover(sent, code, signIn) {
            return try await send(shape, as: .replay(after401For: signIn), building: build)
        }
        if http.statusCode == 409, code == "sync_revision_expired" { throw PushAPIError.syncRevisionExpired }
        if request.returnedStatuses.contains(http.statusCode) { return answer }
        let snippet = String(data: data.prefix(512), encoding: .utf8) ?? ""
        let path = urlRequest.url?.path ?? ""
        logger.error("\(http.statusCode, privacy: .public) \(path, privacy: .private): \(snippet, privacy: .private)")
        await gate.note(statusCode: http.statusCode, code: code, sentAt: sentAt, from: urlRequest.url)
        throw PushAPIError.httpStatus(http.statusCode, body: snippet, accessToken: sent.map { .init(value: $0) })
    }

    @MainActor private var gate: APIVersionGate { versionGate ?? .shared }

    private func makeURLRequest(_ request: BackendRequest) throws -> URLRequest {
        guard let url = Self.url(base: request.baseURLOverride ?? baseURL(), path: request.segments, query: request.query) else {
            throw PushAPIError.invalidResponse
        }
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = request.method
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body = request.body {
            urlRequest.httpBody = body
            urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        for (name, value) in request.headers { urlRequest.setValue(value, forHTTPHeaderField: name) }
        if let timeout = request.timeout { urlRequest.timeoutInterval = timeout }
        if let cachePolicy = request.cachePolicy { urlRequest.cachePolicy = cachePolicy }
        return request.conditional?.request(urlRequest) ?? urlRequest
    }

    static func apiBase(_ server: URL) -> URL {
        guard server.lastPathComponent == "v3" else { return server }
        return server.deletingLastPathComponent().appendingPathComponent(apiVersion)
    }

    static func url(base: URL, path: [String], query: [URLQueryItem] = []) -> URL? {
        guard var components = URLComponents(url: apiBase(base), resolvingAgainstBaseURL: false) else { return nil }
        let prefix = components.percentEncodedPath.hasSuffix("/")
            ? String(components.percentEncodedPath.dropLast())
            : components.percentEncodedPath
        components.percentEncodedPath = ([prefix] + path.map(encoded)).joined(separator: "/")
        if !query.isEmpty { components.queryItems = query }
        return components.url
    }

    /// RFC 3986's unreserved characters and `:`, which a course key holds: `urlPathAllowed` also
    /// keeps `/`, `;`, `&` and `=`, which a course number may hold and a server reads as structure.
    static func encoded(_ segment: String) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.~:")
        return segment.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    static func errorCode(in body: Data) -> String? {
        (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["error"] as? String
    }

    static let session: URLSession = makeSession(resourceTimeout: 30)
    static let catalogSession: URLSession = makeSession(resourceTimeout: 60)
    static let pinDocumentSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        return URLSession(configuration: config.refusingDemoRequests())
    }()

    private static func makeSession(resourceTimeout: TimeInterval) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = resourceTimeout
        config.waitsForConnectivity = false
        config.httpAdditionalHeaders = [
            "User-Agent": "TigerDuck-iOS/\(AppVersion.bundleShortVersion ?? "dev")"
        ]
        return URLSession(configuration: config.refusingDemoRequests())
    }

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601WithFractionalSecondsFallback
        return decoder
    }()
}
