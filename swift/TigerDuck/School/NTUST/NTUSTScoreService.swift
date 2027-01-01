import Foundation

enum NTUSTScoreServiceError: LocalizedError {
    case notAuthenticated
    case redirectedToSSO(landedHost: String)
    case invalidResponse
    case parseFailed

    var errorDescription: String? {
        switch self {
        case .notAuthenticated: return String(localized: "common_not_signed_in")
        case .redirectedToSSO:  return String(localized: "error_session_expired")
        case .invalidResponse:  return String(localized: "error_invalid_server_response")
        case .parseFailed:      return String(localized: "score_error_parse_failed")
        }
    }
}

enum NTUSTScoreService {
    static let scoreRootURL = URL.knownGood("https://stuinfosys.ntust.edu.tw/StuScoreQueryServ/")
    private static let scoreDisplayURL = URL.knownGood(
        "https://stuinfosys.ntust.edu.tw/StuScoreQueryServ/StuScoreQuery/DisplayAll"
    )

    static let scoreReportFreshness = FreshnessPolicy(lifetime: 86_400)

    static func fetchScoreReport(
        session: URLSession,
        studentId: String,
        password: String,
        forceRefresh: Bool = false,
        postsPassword: Bool = true,
        for signIn: SignIn
    ) async throws -> (report: ScoreReport, cachedAt: Date) {
        if !forceRefresh,
           let cached = ScoreReportFiles.shared.loadScoreReport(studentId: studentId),
           scoreReportFreshness.isFresh(storedAt: cached.cachedAt) {
            return cached
        }

        if !(try await NTUSTSessionManager.shared.probeCookiesValid(using: session, for: signIn)) {
            let loggedIn = try await SSOLoginService.ensureServiceLogin(
                session: session,
                serviceURL: scoreRootURL,
                studentId: studentId,
                password: password,
                for: signIn,
                postsPassword: postsPassword
            )
            guard loggedIn else { throw NTUSTScoreServiceError.notAuthenticated }
        }

        let html = try await fetchHTML(
            session: session, studentId: studentId, password: password, postsPassword: postsPassword, signIn: signIn
        )
        let report = await Task.detached(priority: .userInitiated) {
            NTUSTScoreParser.parse(html: html)
        }.value
        guard report.holdsAnyTranscriptPart else { throw NTUSTScoreServiceError.parseFailed }

        if signIn.isCurrent {
            let kept = ScoreReportFiles.shared.loadScoreReport(studentId: studentId)?.report
            InboxStore.shared.note(report, replacing: kept, for: signIn)
            ScoreReportFiles.shared.saveScoreReport(report, studentId: studentId)
        }
        return (report, Date())
    }

    static var cachedReportRevision: Int { ScoreReportFiles.shared.revision }

    static func cachedScoreReport(
        studentId: String, files: ScoreReportFiles = .shared
    ) -> (report: ScoreReport, cachedAt: Date)? {
        files.loadScoreReport(studentId: studentId)
    }

    /// Keeps a report no server sent, the demo account's, as if fetched now.
    static func keep(_ report: ScoreReport, studentId: String, files: ScoreReportFiles = .shared, for signIn: SignIn) {
        guard signIn.isCurrent else { return }
        files.saveScoreReport(report, studentId: studentId)
    }

    static func invalidateCache(studentId: String, files: ScoreReportFiles = .shared) {
        files.invalidateScoreReport(studentId: studentId)
    }

    private static func fetchHTML(
        session: URLSession,
        studentId: String,
        password: String,
        postsPassword: Bool,
        signIn: SignIn
    ) async throws -> String {
        let (data, response) = try await session.data(from: scoreDisplayURL)
        try SchoolServerError.check(response)
        guard let html = String(data: data, encoding: .utf8) else {
            throw NTUSTScoreServiceError.invalidResponse
        }

        // Bounced to another host (ssoam2, or the portal a lapsed service session is sent to):
        // re-login silently and retry once. The body check catches an SSO login form served
        // inline with HTTP 200, as stuinfosys has done in Shibboleth maintenance.
        let landedElsewhere = (response as? HTTPURLResponse)?.url?.host != scoreDisplayURL.host
        let bodyIsSSO = HTMLParser.looksLikeSSOLoginBody(html)
        if landedElsewhere || bodyIsSSO {
            let landedHost = AppLogger.landedHost(response.url, service: scoreDisplayURL)
            var outcome = AppLogger.BounceOutcome.failed
            defer {
                AppLogger.serviceBounce(service: "score", landedHost: landedHost, ssoBody: bodyIsSSO, outcome: outcome)
            }
            NTUSTSessionManager.shared.dropServiceCookies(for: scoreDisplayURL)
            let loggedIn = try await SSOLoginService.ensureServiceLogin(
                session: session,
                serviceURL: scoreRootURL,
                studentId: studentId,
                password: password,
                for: signIn,
                postsPassword: postsPassword
            )
            guard loggedIn else { throw NTUSTScoreServiceError.notAuthenticated }

            let (retryData, retryResp) = try await session.data(from: scoreDisplayURL)
            try SchoolServerError.check(retryResp)
            guard let retryHTML = String(data: retryData, encoding: .utf8) else {
                throw NTUSTScoreServiceError.invalidResponse
            }
            let retryHost = (retryResp as? HTTPURLResponse)?.url?.host
            if retryHost != scoreDisplayURL.host || HTMLParser.looksLikeSSOLoginBody(retryHTML) {
                outcome = .bouncedAgain
                throw NTUSTScoreServiceError.redirectedToSSO(
                    landedHost: AppLogger.landedHost(retryResp.url, service: scoreDisplayURL)
                )
            }
            outcome = .recovered
            return retryHTML
        }

        return html
    }
}
