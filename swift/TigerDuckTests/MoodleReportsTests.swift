import Defaults
import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct MoodleReportsTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let site = URL(string: "https://moodle-stub.invalid")!

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        return URLSession(configuration: config)
    }()

    /// A list with a news post, a reply whose ids are strings, an assignment and two unreadable posts.
    private static let list = #"""
    {"notifications": [
      {"id": 5, "component": "mod_forum", "customdata": "{\"cmid\":9,\"instance\":501,\"discussionid\":30,\"postid\":31}"},
      {"id": 4, "component": "mod_forum", "customdata": "{\"instance\":\"502\",\"discussionid\":\"20\",\"postid\":\"77\"}"},
      {"id": 3, "component": "mod_assign", "customdata": "{\"instance\":501,\"discussionid\":40}"},
      {"id": 2, "component": "mod_forum", "customdata": null},
      {"id": 1, "component": "mod_forum", "customdata": "{\"instance\":501}"}
    ], "unreadcount": 0}
    """#

    private struct Round {
        let base = SettingsAPIStub.uniqueBaseURL()
        let token = UUID().uuidString

        var flags: URL { base.appending(path: "me/flags") }
        var reports: URL { base.appending(path: "moodle/reports") }
        var moodle: URL {
            MoodleNotificationPreferencesServiceTests.endpoint(MoodleNotificationListService.listFunction, token: token)
        }
        var sent: [String] {
            SettingsAPIStub.requests(for: reports).compactMap { SettingsAPIStub.bodyData(from: $0).map { String(decoding: $0, as: UTF8.self) } }
        }

        func run(
            flags answer: String?, list: String = MoodleReportsTests.list, checkedAt: Date? = nil, stored: Bool = true,
            while wanted: @MainActor () -> Bool = { true }
        ) async {
            if let answer { SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(answer.utf8)), for: flags) }
            SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(list.utf8)), for: moodle)
            SettingsAPIStub.enqueue(.init(statusCode: 204, body: Data()), for: reports)
            await withExclusiveRealDefaults {
                let saved = Defaults[.moodleReportCheckedAt]
                defer { Defaults[.moodleReportCheckedAt] = saved }
                Defaults[.moodleReportCheckedAt] = checkedAt
                _ = try? await MoodleReports.sendIfDue(
                    for: testSignIn, now: MoodleReportsTests.now,
                    client: BackendClient(baseURL: { base }, session: MoodleReportsTests.session, auth: .signedIn { "Bearer A0" }),
                    tokens: .init(stored: { stored ? token : nil }, renew: { _ in
                        Issue.record("a report posted the password")
                        return token
                    }),
                    session: MoodleReportsTests.session, siteURL: MoodleReportsTests.site, while: wanted
                )
                #expect(Defaults[.moodleReportCheckedAt] != nil)
            }
        }
    }

    private static let on = #"{"flags": {"moodle_reports": true}}"#

    @Test("the forum discussions of the list go to the backend, by their ids alone")
    func sendsTheDiscussions() async throws {
        let round = Round()
        await round.run(flags: Self.on)

        let body = try #require(round.sent.first)
        let sent = try JSONDecoder().decode([String: [[String: Int]]].self, from: Data(body.utf8))
        #expect(sent == ["discussions": [["forum_id": 501, "discussion_id": 30], ["forum_id": 502, "discussion_id": 20]]])
        #expect(round.sent.count == 1)
    }

    @Test("Moodle is asked for the student's own newest, and only while the flag is on", arguments: [
        (on, 1), (#"{"flags": {"moodle_reports": false}}"#, 0), (#"{"flags": {}}"#, 0), (nil, 0),
    ] as [(String?, Int)])
    func asksMoodleOnlyWithTheFlag(flags: String?, asked: Int) async {
        let round = Round()
        await round.run(flags: flags)

        let bodies = SettingsAPIStub.requests(for: round.moodle).compactMap { SettingsAPIStub.bodyData(from: $0) }
            .map { String(decoding: $0, as: UTF8.self) }
        #expect(bodies == Array(repeating: "wstoken=\(round.token)&useridto=0&newestfirst=1&limit=50&offset=0", count: asked))
        #expect(round.sent.count == asked)
    }

    @Test("one answer tells of every flag, and a failed read is not kept")
    func flagsAreReadOnce() async throws {
        let base = SettingsAPIStub.uniqueBaseURL()
        let flags = base.appending(path: "me/flags")
        let client = BackendClient(baseURL: { base }, session: Self.session, auth: .signedIn { "Bearer A0" })
        SettingsAPIStub.enqueue(.init(statusCode: 500, body: Data()), for: flags)
        SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(Self.on.utf8)), for: flags)

        await #expect(throws: (any Error).self) { try await FeatureFlag.moodleReports.isOn(for: testSignIn, client: client) }
        #expect(try await FeatureFlag.moodleReports.isOn(for: testSignIn, client: client))
        #expect(try await !FeatureFlag.backgroundCache.isOn(for: testSignIn, client: client))
        #expect(SettingsAPIStub.requests(for: flags).count == 2)
    }

    @Test("a round comes at most every 30 minutes, and at once under a clock set back", arguments: [
        (nil, 1), (1799, 0), (1800, 1), (-60, 1),
    ] as [(TimeInterval?, Int)])
    func waitsBetweenRounds(age: TimeInterval?, asked: Int) async {
        let round = Round()
        await round.run(flags: Self.on, checkedAt: age.map { Self.now - $0 })

        #expect(SettingsAPIStub.requests(for: round.flags).count == asked)
    }

    @Test("a class table switched off during the round sends nothing")
    func stopsWithTheSwitch() async {
        let round = Round()
        var asked = 0
        await round.run(flags: Self.on) {
            asked += 1
            return asked == 1
        }

        #expect(asked == 2)
        #expect(round.sent.isEmpty)
    }

    @Test("a list without a forum post sends nothing")
    func nothingToReport() async {
        let round = Round()
        await round.run(flags: Self.on, list: #"{"notifications": [], "unreadcount": 0}"#)

        #expect(round.sent.isEmpty)
    }

    @Test("a missing or rejected Moodle token ends the round without a sign-in", arguments: [true, false])
    func neverSignsIn(stored: Bool) async {
        let round = Round()
        await round.run(flags: Self.on, list: #"{"errorcode": "invalidtoken", "message": "Invalid token"}"#, stored: stored)

        #expect(round.sent.isEmpty)
    }
}
