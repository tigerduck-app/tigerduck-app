import Foundation

actor MoodleSiteInfoService {
    static let shared = MoodleSiteInfoService()

    nonisolated struct SiteInfo: Sendable, Equatable {
        let userId: Int
        let functions: Set<String>
        let privateAccessKey: String?
        /// The answer's key has characters other than ASCII letters and digits, so it cannot go into a
        /// file URL's path; `privateAccessKey` is then nil.
        var hasUnusableKey = false
    }

    private let fetch: @Sendable (String) async throws -> SiteInfo
    private var cached: (token: String, info: SiteInfo)?
    private var inFlight: (token: String, task: Task<SiteInfo, Error>)?

    init(fetch: @escaping @Sendable (String) async throws -> SiteInfo = { try await MoodleSiteInfoService.fetchSiteInfo(token: $0) }) {
        self.fetch = fetch
    }

    func userId(token: String) async throws -> Int {
        try await siteInfo(token: token).userId
    }

    func functions(token: String) async throws -> Set<String> {
        try await siteInfo(token: token).functions
    }

    func privateAccessKey(token: String, for signIn: SignIn? = nil) async throws -> String? {
        try await siteInfo(token: token, for: signIn).privateAccessKey
    }

    func siteInfo(token: String, for signIn: SignIn? = nil) async throws -> SiteInfo {
        let checkSignIn: @Sendable () throws -> Void = { if let signIn, !signIn.isCurrent { throw CancellationError() } }
        try checkSignIn()
        if let cached, cached.token == token {
            return cached.info
        }
        if let inFlight, inFlight.token == token {
            let info = try await inFlight.task.value
            try checkSignIn()
            return info
        }
        let fetch = fetch
        let task = Task {
            try checkSignIn()
            return try await fetch(token)
        }
        inFlight = (token, task)
        defer { if inFlight?.task == task { inFlight = nil } }
        let info = try await task.value
        try checkSignIn()
        if inFlight?.task == task { cached = (token, info) }
        return info
    }

    func invalidateCache() {
        cached = nil
        inFlight = nil
    }

    nonisolated static func fetchSiteInfo(
        token: String,
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL
    ) async throws -> SiteInfo {
        let answer = try await MoodleWebserviceClient.call(
            "core_webservice_get_site_info", token: token, as: RawSiteInfo.self, session: session, siteURL: siteURL
        )
        return SiteInfo(
            userId: answer.userid,
            functions: Set((answer.functions ?? []).map(\.name)),
            privateAccessKey: answer.userprivateaccesskey.flatMap { key in key.isEmpty || !usable(key) ? nil : key },
            hasUnusableKey: answer.userprivateaccesskey.map { !$0.isEmpty && !usable($0) } ?? false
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
