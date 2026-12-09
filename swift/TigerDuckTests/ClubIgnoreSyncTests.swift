import Defaults
import Foundation
import Testing
import TigerDuckCore
@testable import TigerDuck

@MainActor
struct ClubIgnoreSyncTests {
    typealias Document = ClubSubscriptionsDocument
    typealias Fixtures = NotificationSettingsFixtures

    private static let at = ClubSubscriptionsDocumentTests.at
    private static let now = Date(timeIntervalSince1970: 1_793_620_800)
    private static let today = TaipeiTime.dayKey(for: now)

    private static func ignoring(_ ignore: Bool, _ id: Int, day: String = today, at minute: Int) -> Document {
        var document = Document()
        document.ignored[id] = .init(value: .init(isIgnored: ignore, day: day), at: at(minute))
        return document
    }

    @Test("the ignores travel in the document, an entry without a readable id, value, day or time reads as absent, and a document without the key loads")
    func wireForm() throws {
        var document = ClubSubscriptionsSyncTests.subscribed([93])
        document.setIgnored(true, activity: 5120, day: "2026-11-06", at: Self.at(6))
        document.setIgnored(true, activity: 5121, day: "2026-11-07", at: Self.at(7))
        document.setIgnored(false, activity: 5121, day: "2026-11-07", at: Self.at(8))

        let object = try ClubSubscriptionsSyncTests.object(document)
        #expect((object["ignored"] as? [String: [String: Any]])?["5120"]?["day"] as? String == "2026-11-06")
        #expect((object["ignored"] as? [String: [String: Any]])?["5120"]?["value"] as? Bool == true)
        #expect((object["ignored"] as? [String: [String: Any]])?["5121"]?["value"] as? Bool == false)
        #expect(Document(json: document.json()) == document)

        let stamp = Self.at(1).text
        let broken = Document(json: Data("""
        {"ignored": {"1": {"value": 1, "day": "2026-11-06", "at": "\(stamp)"}, "2": {"value": true, "day": "11/06", "at": "\(stamp)"},
         "3": {"value": true, "day": "2026-11-06"}, "x": {"value": true, "day": "2026-11-06", "at": "\(stamp)"},
         "4": {"value": true, "day": "2026-11-06", "at": "\(stamp)"}}}
        """.utf8))
        #expect(Array(broken.ignored.keys) == [4])

        let earlier = Document(json: Data(#"{"clubs": {"93": {"subscribed": true, "subscribed_at": "\#(stamp)"}}}"#.utf8))
        #expect(earlier.subscribedIDs == [93])
        #expect(earlier.ignored.isEmpty)
    }

    @Test("stopping an ignore later on one device wins over the ignore on another, whichever side syncs", arguments: [true, false])
    func stoppingWins(stopIsLocal: Bool) {
        let ignored = Self.ignoring(true, 1, at: 0)
        let stopped = Self.ignoring(false, 1, at: 5)

        let merged = stopIsLocal
            ? Document.merged(local: stopped, server: ignored)
            : Document.merged(local: ignored, server: stopped)

        #expect(merged.ignored[1]?.value.isIgnored == false)
        #expect(merged.ignoredDays(from: Self.today).isEmpty)
    }

    @Test("an ignore holds for its activity's day, a second one of the same is no change, and stopping one never made is none")
    func settingAnIgnore() {
        var document = Document()
        document.setIgnored(false, activity: 1, day: Self.today, at: Self.at(1))
        #expect(document.ignored.isEmpty)

        document.setIgnored(true, activity: 1, day: Self.today, at: Self.at(2))
        let once = document
        document.setIgnored(true, activity: 1, day: Self.today, at: Self.at(3))
        #expect(document == once)
        #expect(document.ignoredDays(from: Self.today) == [1: Self.today])

        document.setIgnored(true, activity: 1, day: "2099-01-05", at: Self.at(4))
        #expect(document.ignoredDays(from: Self.today) == [1: "2099-01-05"])
        #expect(document.stamp(at: Self.at(0).date).date > Self.at(4).date)
    }

    @Test("an ignore is kept through the day after its own and gone the day after that")
    func expiry() {
        let day = Self.today
        let document = Self.ignoring(true, 1, day: day, at: 0)

        #expect(document.unexpired(at: Self.now.addingTimeInterval(86_400)).ignored.count == 1)
        #expect(document.unexpired(at: Self.now.addingTimeInterval(2 * 86_400)).ignored.isEmpty)
        #expect(document.ignoredDays(from: TaipeiTime.dayKey(for: Self.now.addingTimeInterval(86_400))).isEmpty)
    }

    @Test("an expired ignore alone is not written out, so a device whose date runs ahead does not undo what another wrote back")
    func expiryAloneWritesNothing() async throws {
        let baseURL = SettingsAPIStub.uniqueBaseURL()
        let url = ClubSubscriptionsSyncTests.documentURL(baseURL)
        var held = ClubSubscriptionsSyncTests.subscribed([33])
        held.ignored[1] = .init(value: .init(isIgnored: true, day: "2020-01-06"), at: Self.at(0))
        SettingsAPIStub.enqueue(try Fixtures.found(try ClubSubscriptionsSyncTests.object(held), revision: 3), for: url)

        let synced = try await ClubSubscriptionsSync.sync(
            local: ClubSubscriptionsSyncTests.subscribed([33]), client: SettingsAPIStub.makeClient(baseURL: baseURL), stored: nil,
            now: Self.now, mayWrite: { true }
        )

        #expect(synced == ClubSubscriptionsSyncTests.subscribed([33]))
        #expect(SettingsAPIStub.requests(for: url).map(\.httpMethod) == ["GET"])
    }

    @Test("a write that carries a change leaves the expired ignores out, and keeps what it does not know: a field of an entry that stays, an entry it cannot read, another key")
    func expiredIgnoresLeaveWithAChange() async throws {
        let baseURL = SettingsAPIStub.uniqueBaseURL()
        let url = ClubSubscriptionsSyncTests.documentURL(baseURL)
        var held = ClubSubscriptionsSyncTests.subscribed([33])
        held.ignored[1] = .init(value: .init(isIgnored: true, day: "2020-01-06"), at: Self.at(0))
        held.ignored[2] = .init(value: .init(isIgnored: true, day: Self.today), at: Self.at(0))
        var server = try ClubSubscriptionsSyncTests.object(held)
        var entries = try #require(server["ignored"] as? [String: Any])
        var staying = try #require(entries["2"] as? [String: Any])
        staying["note"] = "kept"
        entries["2"] = staying
        var leaving = try #require(entries["1"] as? [String: Any])
        leaving["note"] = "gone with its entry"
        entries["1"] = leaving
        entries["9"] = ["shape": "newer"]
        server["ignored"] = entries
        server["future"] = ["x": 1]
        SettingsAPIStub.enqueue(try Fixtures.found(server, revision: 3), for: url)
        SettingsAPIStub.enqueue(try Fixtures.written(revision: 4), for: url)
        var local = held
        local.setIgnored(true, activity: 3, day: Self.today, at: Self.at(5))

        let synced = try await ClubSubscriptionsSync.sync(
            local: local, client: SettingsAPIStub.makeClient(baseURL: baseURL), stored: nil, now: Self.now, mayWrite: { true }
        )

        #expect(synced?.ignored.keys.sorted() == [2, 3])
        let requests = SettingsAPIStub.requests(for: url)
        try #require(requests.map(\.httpMethod) == ["GET", "PUT"])
        let written = try Fixtures.sentDocument(requests[1])
        let ignored = try #require(written["ignored"] as? [String: [String: Any]])
        #expect(ignored.keys.sorted() == ["2", "3", "9"])
        #expect(ignored["2"]?["note"] as? String == "kept")
        #expect(ignored["9"]?["shape"] as? String == "newer")
        #expect((written["future"] as? [String: Any])?["x"] as? Int == 1)
        #expect(try ClubSubscriptionsSyncTests.sent(requests[1]).subscribedIDs == [33])
    }

    @Test("after a 409 the write is decided again on the newer copy: its ignore stays and its expired one leaves")
    func conflict() async throws {
        let baseURL = SettingsAPIStub.uniqueBaseURL()
        let url = ClubSubscriptionsSyncTests.documentURL(baseURL)
        var newer = ClubSubscriptionsSyncTests.subscribed([33])
        newer.ignored[1] = .init(value: .init(isIgnored: true, day: "2020-01-06"), at: Self.at(0))
        newer.ignored[2] = .init(value: .init(isIgnored: true, day: Self.today), at: Self.at(1))
        SettingsAPIStub.enqueue(try Fixtures.found(try ClubSubscriptionsSyncTests.object(ClubSubscriptionsSyncTests.subscribed([33])), revision: 3), for: url)
        SettingsAPIStub.enqueue(try Fixtures.conflict(try ClubSubscriptionsSyncTests.object(newer), revision: 4), for: url)
        SettingsAPIStub.enqueue(try Fixtures.written(revision: 5), for: url)
        var local = ClubSubscriptionsSyncTests.subscribed([33])
        local.setIgnored(true, activity: 3, day: Self.today, at: Self.at(5))

        let synced = try await ClubSubscriptionsSync.sync(
            local: local, client: SettingsAPIStub.makeClient(baseURL: baseURL), stored: nil, now: Self.now, mayWrite: { true }
        )

        #expect(synced?.ignored.keys.sorted() == [2, 3])
        let put = try #require(SettingsAPIStub.requests(for: url).last)
        #expect((try Fixtures.sentDocument(put)["ignored"] as? [String: Any])?.keys.sorted() == ["2", "3"])
        #expect(try Fixtures.sentEnvelope(put)["base_revision"] as? Int == 4)
    }

    @Test("the last ignore to expire leaves the stored document with the next change")
    func lastExpiredIgnore() async throws {
        let baseURL = SettingsAPIStub.uniqueBaseURL()
        let url = ClubSubscriptionsSyncTests.documentURL(baseURL)
        var held = ClubSubscriptionsSyncTests.subscribed([33])
        held.ignored[1] = .init(value: .init(isIgnored: false, day: "2020-01-06"), at: Self.at(0))
        SettingsAPIStub.enqueue(try Fixtures.found(try ClubSubscriptionsSyncTests.object(held), revision: 3), for: url)
        SettingsAPIStub.enqueue(try Fixtures.written(revision: 4), for: url)
        var local = ClubSubscriptionsSyncTests.subscribed([33])
        local.subscribe(93, defaultColor: 0xD35400, at: Self.at(5))

        _ = try await ClubSubscriptionsSync.sync(
            local: local, client: SettingsAPIStub.makeClient(baseURL: baseURL), stored: nil, now: Self.now, mayWrite: { true }
        )

        let put = try #require(SettingsAPIStub.requests(for: url).last)
        #expect(put.httpMethod == "PUT")
        #expect((try Fixtures.sentDocument(put)["ignored"] as? [String: Any])?.isEmpty == true)
        #expect(try ClubSubscriptionsSyncTests.sent(put).subscribedIDs == [33, 93])
    }

    @Test("a device whose date runs behind writes back an ignore another device expired, once")
    func aDeviceBehindWritesItBackOnce() async throws {
        let baseURL = SettingsAPIStub.uniqueBaseURL()
        let url = ClubSubscriptionsSyncTests.documentURL(baseURL)
        let server = ClubSubscriptionsSyncTests.subscribed([33])
        var behind = server
        behind.ignored[1] = .init(value: .init(isIgnored: true, day: Self.today), at: Self.at(0))
        SettingsAPIStub.enqueue(try Fixtures.found(try ClubSubscriptionsSyncTests.object(server), revision: 3), for: url)
        SettingsAPIStub.enqueue(try Fixtures.written(revision: 4), for: url)
        SettingsAPIStub.enqueue(try Fixtures.found(try ClubSubscriptionsSyncTests.object(behind), revision: 4), for: url)
        let client = SettingsAPIStub.makeClient(baseURL: baseURL)

        _ = try await ClubSubscriptionsSync.sync(local: behind, client: client, stored: nil, now: Self.now, mayWrite: { true })
        let ahead = try await ClubSubscriptionsSync.sync(
            local: server, client: client, stored: nil, now: Self.now.addingTimeInterval(3 * 86_400), mayWrite: { true }
        )

        #expect(ahead == server)
        #expect(SettingsAPIStub.requests(for: url).map(\.httpMethod) == ["GET", "PUT", "GET"])
    }

    @Test("a device that still holds an expired ignore takes the server's copy without it and has nothing left to send")
    func adoptingDropsAnExpiredIgnore() async throws {
        try await withExclusiveRealDefaults {
            Defaults.reset(.clubSubscriptions, .clubSubscriptionsPushPending)
            defer { Defaults.reset(.clubSubscriptions, .clubSubscriptionsPushPending) }
            let subscriptions = ClubSubscriptions()
            subscriptions.subscribe(93, for: testSignIn)
            subscriptions.merge(Self.ignoring(true, 1, day: "2020-01-06", at: 0), for: testSignIn)
            let server = subscriptions.document.unexpired(at: AppClock.now())
            #expect(server.ignored.isEmpty)

            subscriptions.adopt(server, for: testSignIn)

            #expect(subscriptions.document == server)
            #expect(!subscriptions.hasUnsentChanges)
        }
    }
}
