import Foundation

actor MoodleSiteInfoService {
    static let shared = MoodleSiteInfoService()

    nonisolated struct SiteInfo: Sendable, Equatable {
        let userId: Int
        let functions: Set<String>
        let privateAccessKey: String?
    }

    private var cached: (token: String, info: SiteInfo)?
    private var inFlight: (token: String, task: Task<SiteInfo, Error>)?

    private init() {}

    func userId(token: String) async throws -> Int {
        try await siteInfo(token: token).userId
    }

    func functions(token: String) async throws -> Set<String> {
        try await siteInfo(token: token).functions
    }

    func privateAccessKey(token: String, for signIn: SignIn? = nil) async throws -> String? {
        try await siteInfo(token: token, for: signIn).privateAccessKey
    }

    private func siteInfo(token: String, for signIn: SignIn? = nil) async throws -> SiteInfo {
        if let cached, cached.token == token {
            return cached.info
        }
        if let inFlight, inFlight.token == token {
            return try await inFlight.task.value
        }
        if let signIn, !signIn.isCurrent { throw CancellationError() }
        let task = Task { try await Self.fetchSiteInfo(token: token) }
        inFlight = (token, task)
        defer { if inFlight?.task == task { inFlight = nil } }
        let info = try await task.value
        cached = (token, info)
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
            // The key goes into a URL path, so anything but letters and digits is no key.
            privateAccessKey: answer.userprivateaccesskey.flatMap { key in
                key.isEmpty || !key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) ? nil : key
            }
        )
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
