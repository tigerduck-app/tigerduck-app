#if os(iOS)
import SwiftUI
import Testing
import TigerDuckCore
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

    @Test("a row reads its pen pal and whether they are paused, and VoiceOver can remove", arguments: ClubScreensTests.looks)
    func rows(look: ClubScreensTests.Look) async throws {
        try await withAccessibilityAutomation {
            let people = [
                Self.person("Ming", Self.some), Self.person("Bob", Self.none, paused: true),
                Self.person("An unusually long nickname that wraps onto a second line", Self.some),
            ]
            let rows = List(people) { person in
                PenPalRow(
                    person: person, penPal: person.penPal!, isPaused: person.isPausedPenPal(ownSyncOff: false),
                    policy: AppPreferences().visualStylePolicy, open: {}, remove: {}
                )
            }
            let window = try ClubScreensTests.show(rows, look: look)
            defer { window.isHidden = true }

            try await waitUntil { accessibilityElement(labeled: "Ming", in: window) != nil }
            let ming = try #require(accessibilityElement(labeled: "Ming", in: window))
            #expect(ming.accessibilityTraits.contains(.button))
            #expect(accessibilityElement(labeled: "Bob, " + String(localized: "a11y_pen_pal_paused"), in: window) != nil)
            #expect(ming.accessibilityCustomActions?.map(\.name) == [String(localized: "pen_pal_end")])
            window.saveSnapshot(as: "pen-pal-rows-\(look.testDescription)-\(UIDevice.current.systemVersion)")
        }
    }

    @Test("a row shows the class under way with how far it is, or else the next one of the day, and nothing after the last")
    func theClassShown() throws {
        let course = { (number: String, periods: [String]) in SDCourse(courseNo: number, courseName: number, schedule: [2: periods]) }
        let courses = [course("CS102", ["6"]), course("CS101", ["3"])]
        func shown(_ hour: Int, _ minute: Int) throws -> PenPalClass? {
            let now = try #require(TaipeiTime.calendar.date(from: DateComponents(year: 2026, month: 9, day: 22, hour: hour, minute: minute)))
            return PenPalClass(courses: courses, at: now, isClassDay: { _ in true }, changes: .empty)
        }
        let before = try #require(try shown(8, 0))
        #expect(before.slot.courseKey == "CS101")
        #expect(before.progress == nil)
        #expect(before.spokenTime == TimeRange.spoken("10:20", "11:10"))
        let during = try #require(try shown(10, 45))
        #expect(during.slot.courseKey == "CS101")
        #expect(try #require(during.progress) > 0 && #require(during.progress) < 1)
        #expect(try #require(try shown(11, 30)).slot.courseKey == "CS102")
        #expect(try shown(20, 0) == nil)
    }

    @Test("a student ID is a letter and eight digits, in either case and with spaces around it")
    func studentIds() {
        for typed in ["B11234567", " b11234567 ", "m11234567"] {
            #expect(PenPalByStudentId.isStudentId(AuthService.normalizedStudentId(typed)), "\(typed)")
        }
        for typed in ["", "B1123456", "B112345678", "11234567", "BB1234567", "B1123456x", "王11234567"] {
            #expect(!PenPalByStudentId.isStudentId(AuthService.normalizedStudentId(typed)), "\(typed)")
        }
    }

    @Test("an avatar shows the end of a Chinese name or the letters of another, and one character when small", arguments: [
        ("王小明", "小明", "王"), ("李四", "李四", "李"), ("Ming Wang", "MW", "M"), ("amy", "A", "A"), ("歐陽 小明", "小明", "歐"),
    ] as [(String, String, String)])
    func initials(name: String, long: String, short: String) {
        #expect(PersonAvatar.initials(of: name) == long)
        #expect(PersonAvatar.initials(of: name, short: true) == short)
        #expect(PersonAvatar.initials(of: " -") == nil)
    }

    @Test("a person has one color by their student ID however a page spells the two, and by their name without one")
    func avatarColor() {
        #expect(PersonAvatar.color(name: "王小明", studentId: "B11300009") == PersonAvatar.color(name: "Wang Hsiao-Ming", studentId: "b11300009"))
        #expect(PersonAvatar.color(name: "王小明", studentId: nil) == TigerDuckTheme.personColor(for: "王小明"))
        #expect(Set((1...60).map { PersonAvatar.color(name: "", studentId: "B113000\($0 + 10)") }).count == 6)
    }

    @Test("while one pen pal is being removed, another cannot be asked about")
    func oneRemovalAtATime() async throws {
        let world = Self.store([Self.person("Ming", Self.some), Self.person("Bob", Self.none)])
        defer { try? FileManager.default.removeItem(at: world.folder) }
        let model = ShownPersonModel(store: world.store) { _, _, _ in nil }
        let ending = model.penPal.end(world.store.people[0], for: endedTestSignIn)
        model.startEndingPenPal(world.store.people[1])
        #expect(!model.penPal.asksToEnd)

        await ending?.value
        model.startEndingPenPal(world.store.people[1])
        #expect(model.penPal.asksToEnd)
        #expect(model.personInAlert?.nickname == "Bob")
    }
}
#endif
