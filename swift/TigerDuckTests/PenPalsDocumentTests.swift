import Defaults
import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct PenPalsDocumentTests {
    typealias Document = PenPalsDocument
    typealias Fixtures = NotificationSettingsFixtures

    static let ming = UUID(uuidString: "0B6F2B0E-52C7-4B0C-9E0F-6A1F4C1D2E3F")!
    static let hua = UUID(uuidString: "1C7A3C1F-63D8-4C1D-AF10-7B2A5D2E3F40")!
    static let yun = UUID(uuidString: "2D8B4D20-74E9-4D2E-B021-8C3B6E3F4051")!

    static func at(_ minute: Int) -> DocumentStamp {
        DocumentStamp(Date(timeIntervalSince1970: 1_796_780_700 + TimeInterval(minute * 60)))
    }

    static func entry(nickname: String? = nil, _ nicknameAt: Int = 0, section: String? = nil, _ sectionAt: Int = 0) -> Document.Entry {
        Document.Entry(
            nickname: nickname.map { .init(value: $0, at: at(nicknameAt)) },
            section: section.map { .init(value: $0, at: at(sectionAt)) }
        )
    }

    static func penPal(_ id: UUID, _ nickname: String? = nil, placement: ImportedPerson.Placement = .rotation) -> ImportedPerson {
        let record = ImportedPerson.PenPal(
            name: "王小明", pairedAt: Date(timeIntervalSince1970: 1_796_700_000),
            allowsMe: PenPalAPI.Allows(liveClassTable: true, clubs: false, assignments: false),
            iAllow: PenPalAPI.Allows(liveClassTable: true, clubs: false, assignments: false)
        )
        return ImportedPerson(
            id: id, studentId: "B11300009", nickname: nickname ?? "王小明 B11300009", importedAt: Date(timeIntervalSince1970: 1_796_780_700),
            sharedAt: nil, terms: [], placement: placement, penPal: record
        )
    }

    static func imported(_ nickname: String, placement: ImportedPerson.Placement = .rotation) -> ImportedPerson {
        ImportedPerson(
            id: UUID(), studentId: nil, nickname: nickname, importedAt: Date(timeIntervalSince1970: 1_796_780_700),
            sharedAt: nil, terms: [], placement: placement
        )
    }

    private final class Folder {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("PenPalsDocumentTests-\(UUID().uuidString)", isDirectory: true)
        deinit { try? FileManager.default.removeItem(at: url) }

        @MainActor
        func list(_ people: [ImportedPerson]) -> ImportedClassTableStore {
            let store = ImportedClassTableStore(
                fileURL: url.appendingPathComponent("imported_class_tables.json"), signedInStudentId: { "B11300000" }
            )
            store.update(for: testSignIn) { $0 = people }
            return store
        }
    }

    @Test("the document is written as the backend and the Android app read it, with pairing IDs in lower case")
    func wireForm() throws {
        var document = Document()
        document.setNickname("阿明", of: Self.ming, at: Self.at(1))
        document.setSection("other", of: Self.ming, at: Self.at(2))
        document.record([Self.penPal(Self.hua), Self.penPal(Self.ming, "阿明", placement: .other)], at: Self.at(3))
        document.setOwnNickname("小華", at: Self.at(4))

        let object = try #require(try JSONSerialization.jsonObject(with: document.json()) as? [String: Any])

        let ming = try #require((object["pen_pals"] as? [String: [String: String]])?["0b6f2b0e-52c7-4b0c-9e0f-6a1f4c1d2e3f"])
        #expect(ming == [
            "nickname": "阿明", "nickname_at": Self.at(1).text, "section": "other", "section_at": Self.at(2).text,
        ])
        let order = try #require(object["order"] as? [String: Any])
        #expect(order["ids"] as? [String] == [Document.key(Self.hua), Document.key(Self.ming)])
        #expect(order["at"] as? String == Self.at(3).text)
        #expect(object["own"] as? [String: String] == ["nickname": "小華", "nickname_at": Self.at(4).text])
        #expect(Document(json: document.json()) == document)
    }

    @Test("a value without its time, of the wrong type or under an ID in upper case is read as far as it can be")
    func lenientRead() {
        let document = Document(json: Data(#"""
        {"pen_pals": {"0B6F2B0E-52C7-4B0C-9E0F-6A1F4C1D2E3F": {"nickname": "阿明", "nickname_at": "2026-12-09T02:00:00.123456+00:00", "section": "other"},
                      "1c7a3c1f-63d8-4c1d-af10-7b2a5d2e3f40": {"nickname": 7, "nickname_at": "2026-12-09T02:00:00.000Z"}},
         "order": {"ids": ["0B6F2B0E-52C7-4B0C-9E0F-6A1F4C1D2E3F"], "at": "never"}, "own": "?"}
        """#.utf8))

        #expect(document.penPals.keys.sorted() == [Document.key(Self.ming)])
        #expect(document.penPals[Document.key(Self.ming)]?.nickname?.value == "阿明")
        let twice = Document(json: Data(#"""
        {"pen_pals": {"0B6F2B0E-52C7-4B0C-9E0F-6A1F4C1D2E3F": {"nickname": "old", "nickname_at": "2026-12-09T02:00:00.000Z"},
                      "0b6f2b0e-52c7-4b0c-9e0f-6a1f4c1d2e3f": {"nickname": "new", "nickname_at": "2026-12-09T03:00:00.000Z"},
                      "0b6F2b0e-52c7-4b0c-9e0f-6a1f4c1d2e3f": {"section": "other", "section_at": "2026-12-09T01:00:00.000Z"}}}
        """#.utf8))
        #expect(twice.penPals[Document.key(Self.ming)]?.nickname?.value == "new")
        #expect(twice.penPals[Document.key(Self.ming)]?.section?.value == "other")
        #expect(document.penPals[Document.key(Self.ming)]?.section == nil)
        #expect(document.order == nil)
        #expect(document.ownNickname == nil)
        #expect(Document(json: Data("[]".utf8)) == Document())
    }

    @Test("each value takes the side that set it later, and a tie keeps the server's")
    func laterWins() {
        let local = Document(
            penPals: [
                Document.key(Self.ming): Self.entry(nickname: "阿明", 5, section: "rotation", 1),
                Document.key(Self.hua): Self.entry(nickname: "小華", 2),
            ],
            order: .init(value: [Document.key(Self.hua)], at: Self.at(3)),
            ownNickname: .init(value: "mine", at: Self.at(1))
        )
        let server = Document(
            penPals: [
                Document.key(Self.ming): Self.entry(nickname: "Ming", 1, section: "other", 4),
                Document.key(Self.yun): Self.entry(nickname: "雲", 3),
            ],
            order: .init(value: [Document.key(Self.ming)], at: Self.at(3)),
            ownNickname: .init(value: "theirs", at: Self.at(2))
        )

        let merged = Document.merged(local: local, server: server)

        #expect(merged.penPals[Document.key(Self.ming)] == Self.entry(nickname: "阿明", 5, section: "other", 4))
        #expect(merged.penPals[Document.key(Self.hua)] == Self.entry(nickname: "小華", 2))
        #expect(merged.penPals[Document.key(Self.yun)] == Self.entry(nickname: "雲", 3))
        #expect(merged.order?.value == [Document.key(Self.ming)])
        #expect(merged.ownNickname?.value == "theirs")
    }

    @Test("an edit is stamped after every value the document holds, so one a wrong clock stamped ahead cannot outlast it")
    func stampsMoveForward() throws {
        let ahead = try #require(DocumentStamp("2099-01-01T00:00:00.000Z"))
        var document = Document()
        document.setOwnNickname("mine", at: ahead)

        let stamp = document.stamp(at: Date(timeIntervalSince1970: 1_796_780_700))

        #expect(stamp.date > ahead.date)
    }

    @Test("recording the list stamps only what changed, and a pen pal never named or moved gets no entry")
    func recordStampsChanges() {
        var document = Document()
        let people = [Self.penPal(Self.ming), Self.imported("Imported"), Self.penPal(Self.hua)]

        document.record(people, at: Self.at(1))
        #expect(document == Document())

        document.record([Self.penPal(Self.ming, "阿明"), Self.penPal(Self.hua, placement: .longPressMenu)], at: Self.at(2))
        #expect(document.penPals[Document.key(Self.ming)] == Self.entry(nickname: "阿明", 2))
        #expect(document.penPals[Document.key(Self.hua)] == Self.entry(section: "longPressMenu", 2))
        #expect(document.order == nil)

        document.record([Self.penPal(Self.ming), Self.penPal(Self.hua, placement: .longPressMenu)], at: Self.at(3))
        #expect(document.penPals[Document.key(Self.ming)] == Self.entry(nickname: "", 3))
    }

    @Test("a new order keeps, after the pen pals the device lists, the pairings it does not know")
    func orderKeepsUnknownPairings() {
        var document = Document(order: .init(value: [Document.key(Self.yun), Document.key(Self.ming), Document.key(Self.hua)], at: Self.at(1)))

        document.record([Self.penPal(Self.ming), Self.penPal(Self.hua)], at: Self.at(2))
        #expect(document.order?.at == Self.at(1))

        document.record([Self.penPal(Self.hua), Self.penPal(Self.ming)], at: Self.at(3))
        #expect(document.order == .init(value: [Document.key(Self.hua), Document.key(Self.ming), Document.key(Self.yun)], at: Self.at(3)))
    }

    @Test("the document's order moves the pen pals among themselves and leaves each imported class table where it was")
    func orderMergesAroundImports() {
        let first = Self.imported("First"), last = Self.imported("Last", placement: .other)
        let people = [first, Self.penPal(Self.ming), Self.penPal(Self.hua), last, Self.penPal(Self.yun)]
        let document = Document(
            penPals: [
                Document.key(Self.hua): Self.entry(nickname: "小華", 1, section: "other", 1),
                Document.key(Self.ming): Self.entry(nickname: "", 1, section: "somewhere new", 1),
            ],
            order: .init(value: [Document.key(Self.yun), "9e9c5e31-85fa-4e3f-c132-9d4c7f405162", Document.key(Self.hua)], at: Self.at(1))
        )

        let shown = document.applied(to: people)

        #expect(shown.map(\.id) == [first.id, Self.yun, Self.hua, last.id, Self.ming])
        #expect(shown.map(\.nickname) == ["First", "王小明 B11300009", "小華", "Last", "王小明 B11300009"])
        #expect(shown.map(\.placement) == [.rotation, .rotation, .other, .other, .rotation])
        #expect(Document().applied(to: [Self.penPal(Self.ming, "王大明 B11300009")]).first?.nickname == "王小明 B11300009")
        var recorded = document
        recorded.record(shown, at: Self.at(9))
        #expect(recorded.order == document.order)
        #expect(recorded.penPals[Document.key(Self.hua)] == document.penPals[Document.key(Self.hua)])
    }

    @Test("a rename or a move of a pen pal is stamped and marked unsent, and one of an imported class table is not")
    func listEditsAreRecorded() async throws {
        try await withExclusiveRealDefaults {
            Defaults.reset(.penPalsDocument, .penPalsDocumentPushPending)
            defer { Defaults.reset(.penPalsDocument, .penPalsDocumentPushPending) }
            let folder = Folder()
            let imported = Self.imported("Imported")
            let list = folder.list([imported, Self.penPal(Self.ming), Self.penPal(Self.hua)])
            let preferences = PenPalPreferences(list: list, now: { Self.at(1).date })
            var changes = 0
            preferences.onChange = { changes += 1 }
            list.onEdit = { preferences.recordList(for: $0) }

            list.rename(imported.id, to: "Still imported", for: testSignIn)
            #expect(!preferences.hasUnsentChanges)

            list.rename(Self.ming, to: "阿明", for: testSignIn)
            list.move(Self.hua, to: .rotation, before: Self.ming, for: testSignIn)

            #expect(changes == 2)
            #expect(preferences.hasUnsentChanges)
            #expect(preferences.stored.penPals[Document.key(Self.ming)]?.nickname?.value == "阿明")
            #expect(preferences.stored.order?.value == [Document.key(Self.hua), Document.key(Self.ming)])
            #expect(PenPalPreferences(list: list).stored == preferences.stored)

            let before = preferences.stored
            preferences.setOwnNickname("late", for: endedTestSignIn)
            preferences.adopt(Document(ownNickname: .init(value: "late", at: Self.at(9))), for: endedTestSignIn)
            #expect(preferences.stored == before)
            #expect(changes == 2)
            #expect(FullSyncOutcome.synced.after(.failed) == .failed)
            #expect(FullSyncOutcome.failed.after(.synced) == .failed)
            #expect(FullSyncOutcome.synced.after(.skipped) == .skipped)

            preferences.forget()
            #expect(preferences.stored == Document())
            #expect(!preferences.hasUnsentChanges)
            #expect(PenPalPreferences(list: list).stored == Document())
        }
    }

    @Test("a rename of the demo account's pen pal is kept and not marked unsent")
    func theDemoAccountsRename() async throws {
        try await withExclusiveRealDefaults {
            Defaults.reset(.penPalsDocument, .penPalsDocumentPushPending)
            defer { Defaults.reset(.penPalsDocument, .penPalsDocumentPushPending) }
            let folder = Folder()
            let list = folder.list([Self.penPal(Self.ming)])
            let preferences = PenPalPreferences(list: list, now: { Self.at(1).date })
            list.onEdit = { preferences.recordList(for: $0) }

            list.rename(Self.ming, to: "阿明", for: DemoAccountTests.demoSignIn())

            #expect(preferences.stored.penPals[Document.key(Self.ming)]?.nickname?.value == "阿明")
            #expect(!preferences.hasUnsentChanges)
        }
    }

    @Test("a write keeps a pairing the device does not know and sends no entry of one the list lost, and the order the backend pruned settles")
    func unknownPairingsSurviveAndEndedOnesAreNotSent() async throws {
        try await withExclusiveRealDefaults {
            Defaults.reset(.penPalsDocument, .penPalsDocumentPushPending)
            let syncWasOn = Defaults[.cloudSyncEnabled]
            Defaults[.cloudSyncEnabled, for: testSignIn] = true
            defer {
                Defaults.reset(.penPalsDocument, .penPalsDocumentPushPending)
                Defaults[.cloudSyncEnabled, for: testSignIn] = syncWasOn
            }
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let url = baseURL.appendingPathComponent("settings/pen_pals")
            let folder = Folder()
            let list = folder.list([Self.penPal(Self.ming), Self.penPal(Self.hua)])
            let preferences = PenPalPreferences(list: list, now: { Self.at(5).date })
            let syncer = StampedDocumentSyncer(store: preferences, startingSignIn: { testSignIn }) { _ in
                SettingsAPIStub.makeClient(baseURL: baseURL)
            }
            list.onEdit = { preferences.recordList(for: $0) }
            list.rename(Self.ming, to: "阿明", for: testSignIn)
            list.rename(Self.hua, to: "小華", for: testSignIn)
            list.move(Self.hua, to: .rotation, before: Self.ming, for: testSignIn)
            list.update(for: testSignIn) { $0.removeAll { $0.id == Self.hua } }
            let server = Document(
                penPals: [Document.key(Self.yun): Self.entry(nickname: "雲", 1, section: "other", 1)],
                order: .init(value: [Document.key(Self.yun)], at: Self.at(1))
            )
            var held = try #require(try JSONSerialization.jsonObject(with: server.json()) as? [String: Any])
            held["future"] = ["x": 1]
            SettingsAPIStub.enqueue(try Fixtures.found(held, revision: 4), for: url)
            SettingsAPIStub.enqueue(try Fixtures.written(revision: 5), for: url)

            #expect(await syncer.sync() == .synced)

            let requests = SettingsAPIStub.requests(for: url)
            try #require(requests.map(\.httpMethod) == ["GET", "PUT"])
            let sent = try Fixtures.sentDocument(requests[1])
            let entries = try #require(sent["pen_pals"] as? [String: Any])
            #expect(entries.keys.sorted() == [Document.key(Self.ming), Document.key(Self.yun)].sorted())
            #expect(sent["future"] as? [String: Int] == ["x": 1])
            #expect(!preferences.hasUnsentChanges)
            #expect(preferences.stored.penPals.keys.sorted() == [Document.key(Self.ming), Document.key(Self.yun)].sorted())
            #expect(list.people.map(\.nickname) == ["阿明"])
            let order = try #require(sent["order"] as? [String: Any])
            #expect(order["ids"] as? [String] == [Document.key(Self.hua), Document.key(Self.ming)])

            var stored = sent
            stored["order"] = ["ids": [Document.key(Self.ming)], "at": try #require(order["at"] as? String)]
            SettingsAPIStub.enqueue(try Fixtures.found(stored, revision: 5), for: url)
            #expect(await syncer.sync() == .synced)

            #expect(SettingsAPIStub.requests(for: url).map(\.httpMethod) == ["GET", "PUT", "GET"])
            #expect(preferences.stored.order?.value == [Document.key(Self.ming)])

            var ended = stored
            ended["pen_pals"] = [String: Any]()
            SettingsAPIStub.enqueue(try Fixtures.found(ended, revision: 6), for: url)
            #expect(await syncer.sync() == .synced)

            #expect(SettingsAPIStub.requests(for: url).map(\.httpMethod) == ["GET", "PUT", "GET", "GET"])
            #expect(preferences.stored.penPals.isEmpty)
        }
    }

    @Test("the server's copy names and places the list's pen pals, not while TigerSync is off, and is not kept when the list cannot be saved")
    func theServersCopyIsApplied() async throws {
        try await withExclusiveRealDefaults {
            Defaults.reset(.penPalsDocument, .penPalsDocumentPushPending)
            let syncWasOn = Defaults[.cloudSyncEnabled]
            defer {
                Defaults.reset(.penPalsDocument, .penPalsDocumentPushPending)
                Defaults[.cloudSyncEnabled, for: testSignIn] = syncWasOn
            }
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let url = baseURL.appendingPathComponent("settings/pen_pals")
            let folder = Folder()
            let imported = Self.imported("Imported")
            let list = folder.list([Self.penPal(Self.ming), imported, Self.penPal(Self.hua)])
            let preferences = PenPalPreferences(list: list)
            let syncer = StampedDocumentSyncer(store: preferences, startingSignIn: { testSignIn }) { _ in
                SettingsAPIStub.makeClient(baseURL: baseURL)
            }
            let server = Document(
                penPals: [Document.key(Self.hua): Self.entry(nickname: "小華", 1, section: "longPressMenu", 1)],
                order: .init(value: [Document.key(Self.hua), Document.key(Self.ming)], at: Self.at(1)),
                ownNickname: .init(value: "我", at: Self.at(1))
            )
            let held = try #require(try JSONSerialization.jsonObject(with: server.json()) as? [String: Any])

            Defaults[.cloudSyncEnabled, for: testSignIn] = false
            #expect(await syncer.sync() == .skipped)
            #expect(SettingsAPIStub.requests(for: url).isEmpty)

            Defaults[.cloudSyncEnabled, for: testSignIn] = true
            SettingsAPIStub.enqueue(try Fixtures.found(held, revision: 2), for: url)
            #expect(await syncer.sync() == .synced)

            #expect(SettingsAPIStub.requests(for: url).map(\.httpMethod) == ["GET"])
            #expect(list.people.map(\.id) == [Self.hua, imported.id, Self.ming])
            #expect(list.people.map(\.nickname) == ["小華", "Imported", "王小明 B11300009"])
            #expect(list.people.first?.placement == .longPressMenu)
            #expect(preferences.ownNickname == "我")
            #expect(!preferences.hasUnsentChanges)

            let kept = preferences.stored
            try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.url.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.url.path) }
            var renamed = server
            renamed.setNickname("華", of: Self.hua, at: Self.at(2))
            preferences.adopt(renamed, for: testSignIn)

            #expect(preferences.stored == kept)
            #expect(list.people.first?.nickname == "小華")
        }
    }
}
