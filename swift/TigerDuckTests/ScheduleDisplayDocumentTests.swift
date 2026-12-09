import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct ScheduleDisplayDocumentTests {
    typealias Document = ScheduleDisplayDocument
    typealias Fixtures = NotificationSettingsFixtures

    private static let at = ClubSubscriptionsDocumentTests.at
    private static let before = DocumentStamp(Date(timeIntervalSince1970: 0))

    private static func url(_ baseURL: URL) -> URL {
        baseURL.appendingPathComponent("settings/schedule_display")
    }

    private static func flags(_ flags: [Document.Flag: (Bool, DocumentStamp)]) -> Document {
        Document(flags: flags.mapValues { StampedValue(value: $0.0, at: $0.1) })
    }

    private static func object(_ document: Document) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: document.json()) as? [String: Any])
    }

    @Test("the wire form names each setting and carries its time; an entry another writer left unreadable reads as absent")
    func wireForm() throws {
        var document = Self.flags([.room: (false, Self.at(1)), .allPeriods: (true, Self.at(2))])
        document.cardTextScale = StampedValue(value: 0.9, at: Self.at(3))

        let object = try Self.object(document)

        #expect(Set(object.keys) == ["room", "periods_abc", "card_text_scale"])
        #expect((object["room"] as? [String: Any])?["value"] as? Bool == false)
        #expect((object["room"] as? [String: Any])?["at"] as? String == Self.at(1).text)
        #expect((object["card_text_scale"] as? [String: Any])?["value"] as? Double == 0.9)
        #expect(Document(json: document.json()) == document)

        let stamp = Self.at(1).text
        let odd = Document(json: Data(#"""
        {"room": {"value": 0, "at": "\#(stamp)"}, "pin_today": {"value": true}, "outline_required": {"value": true, "at": "later"},
         "periods_abc": {"value": true, "at": "\#(stamp)"}, "card_text_scale": {"value": "big", "at": "\#(stamp)"}, "future": 1}
        """#.utf8))
        #expect(odd == Self.flags([.allPeriods: (true, Self.at(1))]))
        #expect(Document(json: Data("[]".utf8)) == Document())
    }

    @Test("two settings changed apart both stay, and of one setting changed twice the later wins whichever side holds it")
    func merge() {
        let phone = Self.flags([.room: (false, Self.at(1)), .pinToday: (true, Self.at(5))])
        let tablet = Self.flags([.outlineRequired: (true, Self.at(2)), .pinToday: (false, Self.at(3))])
        let both = Self.flags([.room: (false, Self.at(1)), .outlineRequired: (true, Self.at(2)), .pinToday: (true, Self.at(5))])

        #expect(Document.merged(local: phone, server: tablet) == both)
        #expect(Document.merged(local: tablet, server: phone) == both)
    }

    @Test("a setting from before the update that differs from the default reaches a device that never changed it")
    func firstSyncOfTwoDevices() async throws {
        let baseURL = SettingsAPIStub.uniqueBaseURL()
        let url = Self.url(baseURL)
        let phone = Self.flags([.room: (false, Self.before)])
        SettingsAPIStub.enqueue(Fixtures.notFound(), for: url)
        SettingsAPIStub.enqueue(try Fixtures.written(revision: 1), for: url)
        SettingsAPIStub.enqueue(try Fixtures.found(try Self.object(phone), revision: 1), for: url)
        let client = SettingsAPIStub.makeClient(baseURL: baseURL)

        _ = try await StampedDocumentSync.sync(local: phone, client: client, stored: nil, mayWrite: { true })
        let tablet = try await StampedDocumentSync.sync(local: Document(), client: client, stored: nil, mayWrite: { true })

        #expect(tablet == phone)
        #expect(SettingsAPIStub.requests(for: url).map(\.httpMethod) == ["GET", "PUT", "GET"])
    }

    @Test("an old choice does not replace a change made after the update, and is not written")
    func anOldChoiceYields() async throws {
        let baseURL = SettingsAPIStub.uniqueBaseURL()
        let url = Self.url(baseURL)
        let phone = Self.flags([.room: (true, Self.at(1))])
        SettingsAPIStub.enqueue(try Fixtures.found(try Self.object(phone), revision: 2), for: url)

        let tablet = try await StampedDocumentSync.sync(
            local: Self.flags([.room: (false, Self.before)]), client: SettingsAPIStub.makeClient(baseURL: baseURL), stored: nil,
            mayWrite: { true }
        )

        #expect(tablet == phone)
        #expect(SettingsAPIStub.requests(for: url).map(\.httpMethod) == ["GET"])
    }

    @Test("a write keeps what this build does not know: another key, and a setting it could not read")
    func unknownKeysSurvive() async throws {
        let baseURL = SettingsAPIStub.uniqueBaseURL()
        let url = Self.url(baseURL)
        var server = try Self.object(Self.flags([.room: (false, Self.at(1))]))
        server["future"] = ["value": 3, "at": Self.at(1).text]
        server["pin_today"] = ["value": "always", "at": Self.at(1).text]
        SettingsAPIStub.enqueue(try Fixtures.found(server, revision: 2), for: url)
        SettingsAPIStub.enqueue(try Fixtures.written(revision: 3), for: url)

        _ = try await StampedDocumentSync.sync(
            local: Self.flags([.outlineRequired: (true, Self.at(4))]), client: SettingsAPIStub.makeClient(baseURL: baseURL), stored: nil,
            mayWrite: { true }
        )

        let written = try Fixtures.sentDocument(try #require(SettingsAPIStub.requests(for: url).last))
        #expect(Set(written.keys) == ["room", "outline_required", "future", "pin_today"])
        #expect((written["pin_today"] as? [String: Any])?["value"] as? String == "always")
    }
}
