import Foundation

nonisolated enum MoodleForumNotificationService {
    static let listFunction = "message_popup_get_popup_notifications"

    struct Discussion: Encodable, Hashable, Sendable {
        let forumId: Int
        let discussionId: Int

        private enum CodingKeys: String, CodingKey {
            case forumId = "forum_id"
            case discussionId = "discussion_id"
        }
    }

    /// The forum discussions the student's 20 newest Moodle notifications name, by ids alone; marks
    /// none as read.
    static func discussions(
        token: String,
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL
    ) async throws -> [Discussion] {
        try await MoodleWebserviceClient.call(
            listFunction,
            // User 0 is the token's own.
            params: [("useridto", "0"), ("newestfirst", "1"), ("limit", "20"), ("offset", "0")],
            token: token,
            as: RawAnswer.self,
            session: session,
            siteURL: siteURL
        ).notifications.compactMap(\.discussion)
    }
}

private nonisolated struct RawAnswer: Decodable, Sendable {
    struct Notification: Decodable, Sendable {
        let component: String?
        let customdata: String?

        /// Moodle writes the ids as numbers or as strings of digits, by the site's database driver.
        var discussion: MoodleForumNotificationService.Discussion? {
            guard component == "mod_forum", let customdata,
                  let fields = try? JSONSerialization.jsonObject(with: Data(customdata.utf8)) as? [String: Any],
                  let forum = Self.id(fields["instance"]), let discussion = Self.id(fields["discussionid"])
            else { return nil }
            return .init(forumId: forum, discussionId: discussion)
        }

        private static func id(_ value: Any?) -> Int? {
            let id = value as? Int ?? (value as? String).flatMap(Int.init)
            return id.flatMap { $0 > 0 ? $0 : nil }
        }
    }

    let notifications: [Notification]
}
