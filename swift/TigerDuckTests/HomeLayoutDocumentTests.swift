import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct HomeLayoutDocumentTests {
    typealias Document = HomeLayoutDocument
    typealias Fixtures = NotificationSettingsFixtures

    private static let at = ClubSubscriptionsDocumentTests.at

    private static func url(_ baseURL: URL) -> URL {
        baseURL.appendingPathComponent("settings/home_layout")
    }

    private static func tabs(_ tabs: [String], _ minute: Int) -> Document {
        var document = Document()
        document.set(.tabs, to: tabs, at: at(minute))
        return document
    }

    private static func object(_ document: Document) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: document.json()) as? [String: Any])
    }

    private static func newer(_ document: Document, tabs: [Any], _ minute: Int) throws -> [String: Any] {
        var object = try Self.object(document)
        object["tabs"] = ["value": tabs, "format": Document.format + 1, "at": at(minute).text, "pinned": true]
        return object
    }

    private static func read(_ object: [String: Any]) throws -> Document {
        Document(json: try JSONSerialization.data(withJSONObject: object))
    }

    @Test("the wire form holds each part whole with its format and time, a section's own title only when it was given one")
    func wireForm() throws {
        let shortcut = WidgetItem(id: "w1", feature: .library, size: .small)
        let sections = [
            HomeSection(
                id: "today-courses", type: .todayCourses, title: HomeSection.HomeSectionType.todayCourses.defaultTitle, sortOrder: 0,
                isVisible: false, widgets: []
            ),
            HomeSection(id: "mine", type: .custom, title: "Quick", sortOrder: 1, isVisible: true, widgets: [shortcut]),
        ]
        var document = Self.tabs(["home", "classTable"], 2)
        document.set(.layout, to: sections.map(HomeSectionWire.init), at: Self.at(1))

        let object = try Self.object(document)

        let layout = try #require(object["layout"] as? [String: Any])
        #expect(layout["format"] as? Int == 1)
        #expect(layout["at"] as? String == Self.at(1).text)
        let written = try #require(layout["value"] as? [[String: Any]])
        #expect(written.map { $0["title"] as? String } == [nil, "Quick"])
        #expect(written.map { $0["visible"] as? Bool } == [false, true])
        #expect((written[1]["shortcuts"] as? [[String: String]]) == [["id": "w1", "feature": "library", "size": "small"]])
        #expect((object["tabs"] as? [String: Any])?["value"] as? [String] == ["home", "classTable"])

        let read = Document(json: document.json())
        #expect(read == document)
        let wire = try JSONDecoder().decode([HomeSectionWire].self, from: try #require(read.readable(.layout)))
        #expect(wire.enumerated().map { $1.section(at: $0) } == sections)
        #expect(Document(json: Data(#"{"tabs": {"value": ["home"], "at": "later", "format": 1}, "layout": 3}"#.utf8)) == Document())
    }

    @Test("the later layout wins whole, whichever side holds it")
    func laterWinsWhole() {
        let phone = Self.tabs(["home", "calendar"], 5)
        let tablet = Self.tabs(["home", "classTable", "library"], 3)

        #expect(Document.merged(local: phone, server: tablet) == phone)
        #expect(Document.merged(local: tablet, server: phone) == phone)
    }

    @Test("a part a newer build wrote stays on the server whatever its time, and the device keeps its own")
    func aNewerFormatStays() async throws {
        let baseURL = SettingsAPIStub.uniqueBaseURL()
        let url = Self.url(baseURL)
        var own = Self.tabs(["home", "calendar"], 9)
        own.set(.layout, to: [HomeSectionWire(HomeSection(id: "a", type: .custom, title: "A", sortOrder: 0, isVisible: true, widgets: []))], at: Self.at(9))
        let server = try Self.newer(Document(), tabs: ["home", ["group": ["gpa"]]], 1)
        SettingsAPIStub.enqueue(try Fixtures.found(server, revision: 4), for: url)
        SettingsAPIStub.enqueue(try Fixtures.written(revision: 5), for: url)

        let synced = try #require(try await StampedDocumentSync.sync(
            local: own, client: SettingsAPIStub.makeClient(baseURL: baseURL), stored: nil, mayWrite: { true }
        ))

        #expect(synced.readable(.tabs) == nil)
        #expect(synced.kept(over: own) == own)
        let requests = SettingsAPIStub.requests(for: url)
        try #require(requests.map(\.httpMethod) == ["GET", "PUT"])
        let written = try Fixtures.sentDocument(requests[1])
        let tabs = try #require(written["tabs"] as? [String: Any])
        #expect(tabs["format"] as? Int == 2)
        #expect(tabs["pinned"] as? Bool == true)
        #expect((tabs["value"] as? [Any])?.count == 2)
        #expect((written["layout"] as? [String: Any])?["format"] as? Int == 1)
    }

    @Test("a layout of this format that this build cannot read, and a newer one however it is shaped, stay as they came and are not written over")
    func whatCannotBeReadStays() async throws {
        let stamp = Self.at(1).text
        let odd = Data(#"""
        {"layout": {"value": [{"id": "a", "type": "countdown", "visible": true, "shortcuts": []}], "format": 1, "at": "\#(stamp)"},
         "tabs": {"value": "phone", "format": "2", "at": "soon"}}
        """#.utf8)
        let server = Document(json: odd)
        #expect(server.readable(.layout) == nil)
        #expect(server.parts.count == 2)
        #expect(try Self.object(server) as NSDictionary == (try JSONSerialization.jsonObject(with: odd) as? NSDictionary))
        var own = Self.tabs(["home", "calendar"], 9)
        own.set(.layout, to: [HomeSectionWire(HomeSection(id: "a", type: .custom, title: "A", sortOrder: 0, isVisible: true, widgets: []))], at: Self.at(9))

        let merged = Document.merged(local: own, server: server)

        #expect(merged == server)
        #expect(merged.kept(over: own) == own)
        #expect(merged.kept(over: Document()) == Document())
        #expect(Document.merged(local: server, server: Document()) == Document())

        let scalar = Document(json: Data(#"{"tabs": {"value": "phone", "format": 1, "at": "\#(stamp)"}}"#.utf8))
        #expect(Document.merged(local: own, server: scalar).parts[.tabs] == scalar.parts[.tabs])
        #expect(scalar.parts[.tabs] != nil && scalar.readable(.tabs) == nil)
    }

    @Test("with only a newer build's part to differ, nothing is written")
    func aNewerFormatAloneWritesNothing() async throws {
        let baseURL = SettingsAPIStub.uniqueBaseURL()
        let url = Self.url(baseURL)
        SettingsAPIStub.enqueue(try Fixtures.found(try Self.newer(Document(), tabs: ["home"], 1), revision: 4), for: url)

        _ = try await StampedDocumentSync.sync(
            local: Self.tabs(["home", "calendar"], 9), client: SettingsAPIStub.makeClient(baseURL: baseURL), stored: nil, mayWrite: { true }
        )

        #expect(SettingsAPIStub.requests(for: url).map(\.httpMethod) == ["GET"])
    }

    @Test("once this build reads the format, the later of the two wins as usual")
    func aReadableFormatMerges() throws {
        var object = try Self.object(Self.tabs(["home"], 1))
        object["tabs"] = ["value": ["home", "library"], "format": Document.format, "at": Self.at(3).text]

        #expect(Document.merged(local: Self.tabs(["home", "calendar"], 2), server: try Self.read(object)).readable(.tabs)
            == Self.tabs(["home", "library"], 3).readable(.tabs))
    }
}
