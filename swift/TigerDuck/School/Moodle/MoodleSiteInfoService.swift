import Foundation

actor MoodleSiteInfoService {
    static let shared = MoodleSiteInfoService()

    nonisolated struct SiteInfo: Sendable, Equatable {
        let userId: Int
        let functions: Set<String>
        let privateAccessKey: String?
        /// A key with characters other than ASCII letters and digits, which cannot go into a file
        /// URL's path; `privateAccessKey` is then nil. Only the check of page text reads it.
        var unusableKey: String? = nil

        var keys: [String] { [privateAccessKey, unusableKey].compactMap(\.self) }
    }

    private struct Lookup {
        let token: String
        let sentAt: ContinuousClock.Instant
        let task: Task<SiteInfo, Error>

        func answers(_ token: String, sentAfter earliest: ContinuousClock.Instant?) -> Bool {
            self.token == token && earliest.map { sentAt >= $0 } ?? true
        }
    }

    private let fetch: @Sendable (String) async throws -> SiteInfo
    private var cached = SignInBound<(lookup: Lookup, info: SiteInfo)?>(empty: nil)
    private var inFlight = SignInBound<Lookup?>(empty: nil)

    init(fetch: @escaping @Sendable (String) async throws -> SiteInfo = { try await MoodleSiteInfoService.fetchSiteInfo(token: $0) }) {
        self.fetch = fetch
    }

    func userId(token: String, for signIn: SignIn) async throws -> Int {
        try await siteInfo(token: token, for: signIn).userId
    }

    func functions(token: String, for signIn: SignIn) async throws -> Set<String> {
        try await siteInfo(token: token, for: signIn).functions
    }

    func privateAccessKey(token: String, for signIn: SignIn) async throws -> String? {
        try await siteInfo(token: token, for: signIn).privateAccessKey
    }

    /// With `earliest`, only an answer to a lookup sent since then counts, shared or not.
    func siteInfo(
        token: String, for signIn: SignIn, sentAfter earliest: ContinuousClock.Instant? = nil
    ) async throws -> SiteInfo {
        guard signIn.isCurrent, !Task.isCancelled else { throw CancellationError() }
        if let cached = cached.value, cached.lookup.answers(token, sentAfter: earliest) { return cached.info }
        let lookup = if let running = inFlight.value, running.answers(token, sentAfter: earliest) {
            running
        } else {
            startLookup(token: token, for: signIn)
        }
        inFlight.set(lookup, for: signIn)
        defer { if inFlight.value?.task == lookup.task { inFlight.set(nil, for: signIn) } }
        let info = try await lookup.task.value
        try Task.checkCancellation()
        guard signIn.isCurrent else { throw CancellationError() }
        if inFlight.value?.task == lookup.task { cached.set((lookup, info), for: signIn) }
        return info
    }

    private func startLookup(token: String, for signIn: SignIn) -> Lookup {
        let sentAt = ContinuousClock.now
        let task = Task { [fetch] in
            try await MoodleWebserviceClient.$signIn.withValue(signIn) {
                guard signIn.isCurrent else { throw CancellationError() }
                return try await fetch(token)
            }
        }
        return Lookup(token: token, sentAt: sentAt, task: task)
    }

    func invalidateCache() {
        cached = SignInBound(empty: nil)
        inFlight = SignInBound(empty: nil)
    }

    nonisolated static func fetchSiteInfo(
        token: String,
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL
    ) async throws -> SiteInfo {
        let answer = try await MoodleWebserviceClient.call(
            "core_webservice_get_site_info", token: token, as: RawSiteInfo.self, session: session, siteURL: siteURL
        )
        let key = answer.userprivateaccesskey.flatMap { $0.isEmpty ? nil : $0 }
        return SiteInfo(
            userId: answer.userid,
            functions: Set((answer.functions ?? []).map(\.name)),
            privateAccessKey: key.flatMap { usable($0) ? $0 : nil },
            unusableKey: key.flatMap { usable($0) ? nil : $0 }
        )
    }

    private nonisolated static func usable(_ key: String) -> Bool {
        key.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    private nonisolated struct RawSiteInfo: Decodable, Sendable {
        struct Function: Decodable, Sendable {
            let name: String
        }

        let userid: Int
        let functions: [Function]?
        let userprivateaccesskey: String?
    }
}
