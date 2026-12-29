import Defaults
import Foundation

/// Tells the backend which course announcements the student's own Moodle notifications name, for it
/// to read a course with a new one at once and to ask Moodle less often about the others
/// (`POST /v4/moodle/reports`, https://github.com/tigerduck-app/tigerduck-backend/blob/main/docs/api-v4.md).
enum MoodleReports {
    private nonisolated struct Flags: Decodable, Sendable {
        let flags: [String: Bool]
    }

    private nonisolated struct Report: Encodable, Sendable {
        struct Discussion: Encodable, Hashable, Sendable {
            let forumId: Int
            let discussionId: Int

            private enum CodingKeys: String, CodingKey {
                case forumId = "forum_id"
                case discussionId = "discussion_id"
            }
        }

        let discussions: [Discussion]
    }

    private static let policy = FreshnessPolicy(lifetime: 30 * 60)

    /// Whether a report went out.
    static func sendIfDue(
        for signIn: SignIn,
        now: Date = Date(),
        client: BackendClient = BackendClient(auth: .account),
        tokens: MoodleWebserviceClient.TokenSource? = nil,
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL,
        while wanted: @MainActor () -> Bool
    ) async throws -> Bool {
        guard !signIn.isDemo, policy.isDue(after: Defaults[.moodleReportCheckedAt], now: now) else { return false }
        Defaults[.moodleReportCheckedAt] = now
        let flags = try await client.send(BackendRequest("GET", "me", "flags").sent(for: signIn), as: Flags.self).flags
        guard flags["moodle_reports"] == true, wanted() else { return false }
        let discussions = try await MoodleNotificationListService.latest(
            for: signIn, tokens: tokens, session: session, siteURL: siteURL
        ).compactMap { notification -> Report.Discussion? in
            guard case .discussion(let id, let forumId) = notification.subject else { return nil }
            return Report.Discussion(forumId: forumId, discussionId: id)
        }
        guard !discussions.isEmpty, wanted() else { return false }
        _ = try await client.send(
            BackendRequest("POST", "moodle", "reports").json(Report(discussions: discussions)).sent(for: signIn)
        )
        return true
    }
}
