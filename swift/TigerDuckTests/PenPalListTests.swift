#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct PenPalListTests {
    private static func person(_ nickname: String, _ allows: PenPalAPI.Allows?, paused: Bool = false) -> ImportedPerson {
        let penPal = allows.map { allows in
            var record = ImportedPerson.PenPal(name: nil, pairedAt: Date(), allowsMe: allows, iAllow: allows)
            record.listed = PenPalAPI.Versions(classTable: "v1", clubs: "none", assignments: "none")
            record.paused = paused
            return record
        }
        return ImportedPerson(
            id: UUID(), studentId: "B11300009", nickname: nickname, importedAt: Date(), sharedAt: nil, terms: [], penPal: penPal
        )
    }

    private static let some = PenPalAPI.Allows(latestClassTable: true, clubs: false, assignments: true)
    private static let none = PenPalAPI.Allows(latestClassTable: false, clubs: false, assignments: false)

    private static func store(_ people: [ImportedPerson]) -> (store: ImportedClassTableStore, folder: URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("PenPalListTests-\(UUID().uuidString)", isDirectory: true)
        let store = ImportedClassTableStore(
            fileURL: folder.appendingPathComponent("imported_class_tables.json"), signedInStudentId: { "B11300000" }
        )
        store.update(for: testSignIn) { $0 = people }
        return (store, folder)
    }

    @Test("the list holds the pen pals alone, by nickname as Finder sorts names")
    func order() {
        let people = [
            Self.person("Ming 10", Self.some), Self.person("copy", nil), Self.person("amy", Self.some), Self.person("Ming 2", Self.none),
            Self.person("Bob", Self.none),
        ]
        #expect(PenPalListView.penPals(in: people).map(\.nickname) == ["amy", "Bob", "Ming 2", "Ming 10"])
    }

    @Test("a row reads its pen pal, whether they are paused and what they may see, and VoiceOver can rename and remove", arguments: ClubScreensTests.looks)
    func rows(look: ClubScreensTests.Look) async throws {
        try await withAccessibilityAutomation {
            let long = "An unusually long nickname that wraps onto a second line"
            let world = Self.store([Self.person("Ming", Self.some), Self.person("Bob", Self.none, paused: true), Self.person(long, Self.some)])
            defer { try? FileManager.default.removeItem(at: world.folder) }
            let window = try ClubScreensTests.show(NavigationStack { PenPalListView(store: world.store) }, look: look)
            defer { window.isHidden = true }

            let paused = "Bob, " + String(localized: "a11y_pen_pal_paused")
            try await waitUntil { accessibilityElement(labeled: "Ming", in: window) != nil }
            let ming = try #require(accessibilityElement(labeled: "Ming", in: window))
            #expect(ming.accessibilityValue == [
                String(localized: "pen_pal_allow_section"), String(localized: "pen_pal_switch_latest"),
                String(localized: "pen_pal_switch_assignments"),
            ].joined(separator: ", "))
            #expect(ming.accessibilityTraits.contains(.button))
            #expect(try #require(accessibilityElement(labeled: paused, in: window)).accessibilityValue ?? "" == "")
            #expect(accessibilityElement(labeled: long, in: window) != nil)
            #expect(Set(exposedAccessibilityLabels(in: window)) == ["Ming", paused, long, String(localized: "pen_pal_list_title")])
            let actions = ming.accessibilityCustomActions?.map(\.name) ?? []
            for name in [String(localized: "class_table_rename_title"), String(localized: "pen_pal_end")] {
                #expect(actions.filter { $0 == name }.count == 1, "\(actions)")
            }
            window.saveSnapshot(as: "pen-pal-list-\(look.testDescription)-\(UIDevice.current.systemVersion)")
        }
    }

    @Test("while one pen pal is being removed, another cannot be asked about")
    func oneRemovalAtATime() async throws {
        let world = Self.store([Self.person("Ming", Self.some), Self.person("Bob", Self.none)])
        defer { try? FileManager.default.removeItem(at: world.folder) }
        let model = ShownPersonModel(store: world.store) { _, _, _ in nil }
        let ending = model.penPal.end(world.store.people[0].id, for: endedTestSignIn)
        model.startEndingPenPal(world.store.people[1])
        #expect(!model.penPal.asksToEnd)

        await ending?.value
        model.startEndingPenPal(world.store.people[1])
        #expect(model.penPal.asksToEnd)
        #expect(model.personInAlert?.nickname == "Bob")
    }

    @Test("without a pen pal the page says so")
    func empty() async throws {
        try await withAccessibilityAutomation {
            let world = Self.store([Self.person("copy", nil)])
            defer { try? FileManager.default.removeItem(at: world.folder) }
            let window = try ClubScreensTests.show(NavigationStack { PenPalListView(store: world.store) }, look: ClubScreensTests.looks[0])
            defer { window.isHidden = true }
            try await waitUntil { accessibilityElement(labeled: String(localized: "pen_pal_list_empty"), in: window) != nil }
        }
    }
}
#endif
