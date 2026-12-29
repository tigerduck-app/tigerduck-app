import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct MoodleNotificationListServiceTests {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        return URLSession(configuration: config)
    }()

    private static func list(_ notifications: String, token: String = UUID().uuidString) async throws -> [MoodleNotification] {
        MoodleNotificationPreferencesServiceTests.answer(
            #"{"notifications": ["# + notifications + #"], "unreadcount": 0}"#,
            function: MoodleNotificationListService.listFunction, token: token
        )
        return try await latest(token: token)
    }

    private static func latest(token: String) async throws -> [MoodleNotification] {
        try await MoodleNotificationListService.latest(
            for: testSignIn, tokens: .init(stored: { token }, renew: { _ in token }), session: session,
            siteURL: URL(string: "https://moodle-stub.invalid")!
        )
    }

    @Test("forum posts and grades are read, with ids as numbers or digits, and other notifications left out")
    func reads() async throws {
        let found = try await Self.list(#"""
            {"id": 4, "component": "mod_forum", "contexturlname": "Midterm &amp; room", "timecreated": 1800000000, "read": true,
             "customdata": "{\"instance\":\"501\",\"discussionid\":\"30\",\"courseid\":\"7\"}"},
            {"id": 3, "component": "mod_assign", "contexturlname": "HW 2", "timecreated": 1799999000, "read": false,
             "customdata": "{\"cmid\":9,\"instance\":12,\"messagetype\":\"feedbackavailable\",\"courseid\":7}"},
            {"id": 2, "component": "mod_assign", "contexturlname": "HW 2", "timecreated": 1799998000, "read": false,
             "customdata": "{\"cmid\":9,\"instance\":12,\"messagetype\":\"submissionreceipt\",\"courseid\":7}"},
            {"id": 1, "component": "moodle", "contexturlname": null, "timecreated": 1799997000, "read": false, "customdata": null}
            """#)

        #expect(found == [
            MoodleNotification(
                id: 4, subject: .discussion(id: 30, forumId: 501), courseId: 7, name: "Midterm & room",
                date: Date(timeIntervalSince1970: 1_800_000_000), isRead: true
            ),
            MoodleNotification(
                id: 3, subject: .graded(assignmentId: 12, cmId: 9), courseId: 7, name: "HW 2",
                date: Date(timeIntervalSince1970: 1_799_999_000), isRead: false
            ),
        ])
    }

    @Test("callers within a minute share one answer")
    func sharesAnAnswer() async throws {
        let token = UUID().uuidString
        _ = try await Self.list("", token: token)
        _ = try await Self.latest(token: token)

        let asked = MoodleNotificationPreferencesServiceTests.bodies(of: MoodleNotificationListService.listFunction, token: token)
        #expect(asked == ["wstoken=\(token)&useridto=0&newestfirst=1&limit=50&offset=0"])
    }
}
