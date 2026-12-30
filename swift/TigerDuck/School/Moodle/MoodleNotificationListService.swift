import Foundation

/// One of the student's Moodle notifications that tells of a forum post or of a grade.
nonisolated struct MoodleNotification: Equatable, Sendable {
    enum Subject: Equatable, Sendable {
        case discussion(id: Int, forumId: Int)
        case graded(assignmentId: Int, cmId: Int)
    }

    let id: Int
    let subject: Subject
    let courseId: Int?
    let name: String
    let date: Date
    let isRead: Bool

    var forumId: Int? {
        if case .discussion(_, let forumId) = subject { forumId } else { nil }
    }
}

enum MoodleNotificationListService {
    nonisolated static let listFunction = "message_popup_get_popup_notifications"
    static let answerFreshness = FreshnessPolicy(lifetime: 60)

    private static let answers = SharedAnswers<String?, [MoodleNotification]>()

    /// The newest first. Marks none as read on Moodle, and never signs in for the list.
    static func latest(
        for signIn: SignIn,
        under freshness: FreshnessPolicy = answerFreshness,
        tokens: MoodleWebserviceClient.TokenSource? = nil,
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL
    ) async throws -> [MoodleNotification] {
        let tokens = (tokens ?? .keychain(for: signIn)).bound(to: signIn).withoutRenewal
        return try await answers.answer(for: await tokens.stored(), under: freshness) {
            try await MoodleWebserviceClient.withRenewingToken(tokens) {
                try await list(token: $0, session: session, siteURL: siteURL)
            }
        }
    }

    static func dropSharedAnswer() {
        answers.removeAll()
    }

    private nonisolated static func list(token: String, session: URLSession, siteURL: URL) async throws -> [MoodleNotification] {
        try await MoodleWebserviceClient.call(
            listFunction,
            // User 0 is the token's own.
            params: [("useridto", "0"), ("newestfirst", "1"), ("limit", "50"), ("offset", "0")],
            token: token,
            as: RawAnswer.self,
            session: session,
            siteURL: siteURL
        ).notifications.compactMap(\.model)
    }
}

private nonisolated struct RawAnswer: Decodable, Sendable {
    struct Notification: Decodable, Sendable {
        let id: Int
        let component: String?
        let customdata: String?
        let contexturlname: String?
        let timecreated: Int?
        let read: Bool?

        var model: MoodleNotification? {
            guard let customdata,
                  let fields = try? JSONSerialization.jsonObject(with: Data(customdata.utf8)) as? [String: Any],
                  let subject = subject(fields) else { return nil }
            return MoodleNotification(
                id: id, subject: subject, courseId: Self.number(fields["courseid"]), name: (contexturlname ?? "").decodingHTMLEntities(),
                date: Date(timeIntervalSince1970: TimeInterval(timecreated ?? 0)), isRead: read ?? false
            )
        }

        private func subject(_ fields: [String: Any]) -> MoodleNotification.Subject? {
            guard let instance = Self.number(fields["instance"]) else { return nil }
            switch component {
            case "mod_forum":
                return Self.number(fields["discussionid"]).map { .discussion(id: $0, forumId: instance) }
            case "mod_assign":
                guard let type = fields["messagetype"] as? String, ["feedbackavailable", "feedbackavailableanon"].contains(type)
                else { return nil }
                return Self.number(fields["cmid"]).map { .graded(assignmentId: instance, cmId: $0) }
            default:
                return nil
            }
        }

        /// Moodle writes the ids as numbers or as strings of digits, by the site's database driver.
        private static func number(_ value: Any?) -> Int? {
            let number = value as? Int ?? (value as? String).flatMap(Int.init)
            return number.flatMap { $0 > 0 ? $0 : nil }
        }
    }

    let notifications: [Notification]
}
