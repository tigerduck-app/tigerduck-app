#if os(iOS)
import Defaults
import Foundation
import Testing
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct PenPalsPageOrderTests {
    private static func penPal(_ minute: Int) -> ImportedPerson {
        let allows = PenPalAPI.Allows(latestClassTable: true, clubs: false, assignments: false)
        return ImportedPerson(
            id: UUID(), studentId: "B11300009", nickname: "\(minute)", importedAt: Date(), sharedAt: nil, terms: [],
            penPal: .init(name: nil, pairedAt: Date(timeIntervalSince1970: TimeInterval(minute * 60)), allowsMe: allows, iAllow: allows)
        )
    }

    private static func with(_ body: (PenPalsPageOrder) throws -> Void) async throws {
        try await withExclusiveRealDefaults {
            Defaults.reset(.penPalsPageDocument, .penPalsPagePushPending)
            defer { Defaults.reset(.penPalsPageDocument, .penPalsPagePushPending) }
            try body(PenPalsPageOrder())
        }
    }

    @Test("pen pals stand by the time they paired until moved, and a new one joins at the end")
    func moving() async throws {
        try await Self.with { order in
            let copy = ImportedPerson(id: UUID(), studentId: nil, nickname: "copy", importedAt: Date(), sharedAt: nil, terms: [])
            var people = [Self.penPal(3), copy, Self.penPal(1), Self.penPal(2)]
            #expect(order.penPals(in: people).map(\.nickname) == ["1", "2", "3"])

            order.move(fromOffsets: [2], toOffset: 0, in: people, for: testSignIn)
            #expect(order.penPals(in: people).map(\.nickname) == ["3", "1", "2"])
            #expect(Defaults[.penPalsPagePushPending])
            people.append(Self.penPal(0))
            #expect(order.penPals(in: people).map(\.nickname) == ["3", "1", "2", "0"])
        }
    }

    @Test("a pen pal's page opens only while the pairing lasts")
    func thePageOfAnEndedPairing() {
        let person = Self.penPal(1)
        #expect(PenPalsPage.penPal(person.id, among: [person]) == .penPal(person.id))
        #expect(PenPalsPage.penPal(person.id, among: []) == nil)
    }

    @Test("a move that changes nothing sends nothing, and one keeps the pairings only another device holds")
    func whatAMoveKeeps() async throws {
        try await Self.with { order in
            let people = [Self.penPal(1), Self.penPal(2), Self.penPal(3)]
            order.move(fromOffsets: [0], toOffset: 1, in: people, for: testSignIn)
            #expect(!Defaults[.penPalsPagePushPending])

            order.move(fromOffsets: [2], toOffset: 0, in: people, for: testSignIn)
            order.move(fromOffsets: [1], toOffset: 0, in: Array(people.dropLast()), for: testSignIn)
            #expect(order.box.document.order?.value == [people[1], people[0], people[2]].map { PenPalsDocument.key($0.id) })
        }
    }

    @Test("the document is written as the backend reads it, the later order wins, and one of another shape reads as none")
    func theDocument() throws {
        let earlier = DocumentStamp(Date(timeIntervalSince1970: 1_796_780_700)), later = DocumentStamp(Date(timeIntervalSince1970: 1_796_780_760))
        let first = PenPalsPageDocument(order: .init(value: ["a"], at: earlier)), second = PenPalsPageDocument(order: .init(value: ["b"], at: later))
        #expect(String(decoding: first.json(), as: UTF8.self) == #"{"order":{"at":"\#(earlier.text)","ids":["a"]}}"#)
        #expect(PenPalsPageDocument(json: first.json()) == first)
        #expect(PenPalsPageDocument.merged(local: first, server: second) == second)
        #expect(PenPalsPageDocument.merged(local: second, server: first) == second)
        #expect(PenPalsPageDocument(json: Data(#"{"order": ["a"]}"#.utf8)).order == nil)
        #expect(PenPalsPageDocument(json: Data("x".utf8)).order == nil)
    }
}
#endif
