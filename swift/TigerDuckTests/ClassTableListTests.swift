#if os(iOS)
import Defaults
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct ClassTableListTests {
    private final class Folder {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClassTableListTests-\(UUID().uuidString)", isDirectory: true)
        var file: URL { url.appendingPathComponent("imported_class_tables.json") }
        deinit { try? FileManager.default.removeItem(at: url) }
    }

    private struct People {
        let store: ImportedClassTableStore
        let ming: UUID
        let hua: UUID
        let lin: UUID
    }

    /// Ming in the rotation, Hua in the long-press menu and Lin in Other, unless `hua` says otherwise.
    private static func people(
        _ folder: Folder, names: [String] = ["Ming", "Hua", "Lin"], hua: ImportedPerson.Placement = .longPressMenu
    ) throws -> People {
        let store = ImportedClassTableStore(fileURL: folder.file, signedInStudentId: { "B11300000" })
        let ids = try names.enumerated().map { index, name in
            let code = ClassTableShareCode(
                format: .tigerDuck, studentId: "B1130000\(index + 1)", sharedAt: nil,
                terms: [ClassTableShareCode.Term(semester: "1151", courseNos: ["CS1010001"])]
            )
            return try #require(store.add(code, nickname: name, courses: [:], for: testSignIn)).id
        }
        store.move(ids[1], to: hua, before: nil, for: testSignIn)
        store.move(ids[2], to: .other, before: nil, for: testSignIn)
        return People(store: store, ming: ids[0], hua: ids[1], lin: ids[2])
    }

    private struct Shown {
        let window: UIWindow
        let list: UICollectionView
        let rows: ClassTableListRows.Coordinator
    }

    private static func show(
        _ store: ImportedClassTableStore, look: ClubScreensTests.Look = ClubScreensTests.looks[0], width: CGFloat = 402,
        preferences: PenPalPreferences = .shared
    ) async throws -> Shown {
        let view = NavigationStack { ClassTableListView(store: store, userName: "B11300000", preferences: preferences) }
        let window = try ClubScreensTests.show(view, look: look, width: width, height: 874)
        var list: UICollectionView?
        try await waitUntil {
            list = window.rootViewController?.view.descendants(ofType: UICollectionView.self).first
            return list?.numberOfSections == 3
        }
        let shown = try #require(list)
        return Shown(window: window, list: shown, rows: try #require(shown.delegate as? ClassTableListRows.Coordinator))
    }

    private static func counts(_ list: UICollectionView) -> [Int] {
        (0..<list.numberOfSections).map { list.numberOfItems(inSection: $0) }
    }

    private static func cell(_ list: UICollectionView, _ item: Int, _ section: Int) -> UICollectionViewListCell? {
        list.layoutIfNeeded()
        return list.cellForItem(at: IndexPath(item: item, section: section)) as? UICollectionViewListCell
    }

    private static func text(of view: UICollectionViewListCell?) -> String? {
        (view?.contentConfiguration as? UIListContentConfiguration)?.text
    }

    private static func label(of view: UICollectionViewListCell?) -> String? {
        view?.accessibilityLabel
    }

    private static let rename = String(localized: "class_table_rename_title")

    private static func placements(_ store: ImportedClassTableStore) -> [ImportedPerson.Placement: [String]] {
        Dictionary(grouping: store.people, by: \.placement).mapValues { $0.map(\.nickname) }
    }

    @Test("the list has the three placements in order, you first with no handle, and a handle and no mark on every imported class table")
    func sectionsAndRows() async throws {
        let people = try Self.people(Folder())
        let shown = try await Self.show(people.store)
        defer { shown.window.isHidden = true }

        #expect(Self.counts(shown.list) == [2, 1, 1])
        let headers = (0..<3).map { section in
            Self.text(of: shown.list.supplementaryView(
                forElementKind: UICollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: section)
            ) as? UICollectionViewListCell)
        }
        #expect(headers == [
            String(localized: "class_table_list_section_double_tap"),
            String(localized: "class_table_list_section_long_press"),
            String(localized: "class_table_list_section_other"),
        ])
        let rows = [(0, 0), (1, 0), (0, 1), (0, 2)].map { Self.cell(shown.list, $0, $1) }
        #expect(rows.map(Self.label(of:)) == ["B11300000", "Ming", "Hua", "Lin"])
        #expect(rows.map { ($0?.contentConfiguration as? UIListContentConfiguration)?.attributedText?.string } == ["B11300000", "Ming", "Hua", "Lin"])
        #expect(rows.map { $0?.accessories.map { $0.accessoryType == .reorder } ?? [] } == [[], [true], [true], [true]])
        let you = try #require(rows[0])
        #expect(you.accessibilityTraits.contains(.button))
        #expect(you.accessibilityCustomActions?.map(\.name) == [Self.rename])
        #expect(shown.rows.deleteAction(at: IndexPath(item: 0, section: 0)) == nil)
    }

    @Test("a tap on an imported class table opens the rename dialog with its nickname, and a cleared nickname shows the student ID")
    func aTapRenames() async throws {
        let people = try Self.people(Folder())
        let shown = try await Self.show(people.store)
        defer { shown.window.isHidden = true }
        let dialogs = try #require(shown.rows.parent?.dialogs)
        let lin = IndexPath(item: 0, section: 2)

        #expect(!dialogs.isRenamingPerson)
        shown.list.delegate?.collectionView?(shown.list, didSelectItemAt: lin)
        #expect(dialogs.isRenamingPerson)
        #expect((dialogs.nicknameDraft, dialogs.nicknamePlaceholder) == ("Lin", "B11300003"))
        dialogs.nicknameDraft = "Lin Lin"
        dialogs.saveNickname()
        #expect(people.store.people.map(\.nickname) == ["Ming", "Hua", "Lin Lin"])

        dialogs.startRenamingPerson(try #require(people.store.people.last))
        dialogs.nicknameDraft = "  "
        #expect(dialogs.canSaveNickname)
        dialogs.saveNickname()
        #expect(people.store.people.map(\.nickname) == ["Ming", "Hua", "B11300003"])
        dialogs.startRenamingPerson(try #require(people.store.people.last))
        #expect(dialogs.nicknameDraft.isEmpty)
    }

    @Test("the menu's remove pen pal asks about the pen pal shown with the pen pal page's confirmation, and does nothing for someone imported")
    func endingThePenPalShown() async throws {
        let people = try Self.people(Folder())
        let allows = PenPalAPI.Allows(liveClassTable: true, clubs: false, assignments: false)
        let pal = ImportedPerson(
            id: UUID(), studentId: "B11300009", nickname: "Pal", importedAt: Date(), sharedAt: nil, terms: [],
            penPal: ImportedPerson.PenPal(name: nil, pairedAt: Date(), allowsMe: allows, iAllow: allows)
        )
        people.store.update(for: testSignIn) { $0 = [pal] + $0 }

        people.store.show(people.hua)
        let imported = ShownPersonModel(store: people.store) { _, _, _ in nil }
        imported.startEndingPenPal()
        #expect(!imported.penPal.asksToEnd)

        people.store.show(pal.id)
        let shown = try await Self.show(people.store)
        defer { shown.window.isHidden = true }
        let dialogs = try #require(shown.rows.parent?.dialogs)
        dialogs.startEndingPenPal()
        #expect(dialogs.personInAlert?.id == pal.id)
        var asked: UIAlertController?
        try await waitUntil {
            var top = shown.window.rootViewController
            while let next = top?.presentedViewController { top = next }
            asked = top as? UIAlertController
            return asked != nil
        }
        let alert = try #require(asked)
        #expect(alert.title == String(format: String(localized: "pen_pal_end_confirm"), "Pal"))
        #expect(alert.message == String(localized: "pen_pal_end_message"))
        #expect(alert.actions.filter { $0.style == .destructive }.map(\.title) == [String(localized: "action_remove")])
    }

    @Test("a pen pal's page closes when they leave the list")
    func thePageClosesWithThePenPal() async throws {
        let people = try Self.people(Folder())
        let allows = PenPalAPI.Allows(liveClassTable: true, clubs: false, assignments: false)
        let penPal = ImportedPerson(
            id: UUID(), studentId: "B11300009", nickname: "Pal", importedAt: Date(), sharedAt: nil, terms: [],
            penPal: ImportedPerson.PenPal(name: nil, pairedAt: Date(), allowsMe: allows, iAllow: allows)
        )
        people.store.update(for: testSignIn) { $0 = [penPal] + $0 }
        let shown = try await Self.show(people.store)
        defer { shown.window.isHidden = true }
        let switches = { shown.window.rootViewController?.view.descendants(ofType: UISwitch.self).count }

        shown.list.delegate?.collectionView?(shown.list, didSelectItemAt: IndexPath(item: 1, section: 0))
        try await waitUntil { switches() == 3 }
        people.store.update(for: testSignIn) { $0.removeAll { $0.id == penPal.id } }

        try await waitUntil { switches() == 0 }
    }

    @Test("the student's own nickname names their row in the list, in the switcher and above their class table, and clearing it shows the student ID again")
    func ownNickname() async throws {
        try await withExclusiveRealDefaults {
            PenPalPreferences.shared.forget()
            defer { PenPalPreferences.shared.forget() }
            let people = try Self.people(Folder())
            let preferences = PenPalPreferences(list: people.store)
            preferences.setOwnNickname("我", for: testSignIn)
            let shown = try await Self.show(people.store, preferences: preferences)
            defer { shown.window.isHidden = true }

            #expect(Self.label(of: Self.cell(shown.list, 0, 0)) == "我")
            preferences.setOwnNickname("", for: testSignIn)
            try await waitUntil { Self.label(of: Self.cell(shown.list, 0, 0)) == "B11300000" }

            PenPalPreferences.shared.setOwnNickname("我", for: testSignIn)
            let rotation = try #require(ClassTableSwitcherEntry.sections(in: people.store, userName: "B11300000").dropFirst().first)
            #expect(rotation.first?.title == "我")
            #expect(PenPalPreferences.shared.tableName(of: nil, studentId: "B11300000") == "我")
            #expect(PenPalPreferences.shared.tableName(of: nil, studentId: nil) == nil)
            #expect(PenPalPreferences.shared.tableName(of: people.store.people.first, studentId: "B11300000") == "Ming")
        }
    }

    @Test("a pen pal's row carries the detail button, says paused or the day its class table stopped, opens their switches on a tap beside the name and by VoiceOver, renames on a tap on the name, and offers no delete; the student's own row renames")
    func penPalRows() async throws {
        let people = try Self.people(Folder())
        let allows = PenPalAPI.Allows(liveClassTable: true, clubs: false, assignments: false)
        let frozen = PenPalAPI.Allows(liveClassTable: false, clubs: false, assignments: false)
        let read = Date(timeIntervalSince1970: 1_796_780_700)
        let term = ImportedPerson.Term(semester: "1151", courseNos: ["CS1010001"], courses: [])
        func penPal(_ name: String, allowsMe: PenPalAPI.Allows = allows, paused: Bool = false, terms: [ImportedPerson.Term] = [term]) -> ImportedPerson {
            var record = ImportedPerson.PenPal(name: nil, pairedAt: read, allowsMe: allowsMe, iAllow: allows)
            record.paused = paused
            return ImportedPerson(id: UUID(), studentId: "B11300009", nickname: name, importedAt: read, sharedAt: nil, terms: terms, penPal: record)
        }
        let pals = [
            penPal("Live"), penPal("Paused", paused: true), penPal("Frozen", allowsMe: frozen),
            penPal("Never read", allowsMe: frozen, terms: []),
        ]
        people.store.update(for: testSignIn) { $0 = pals + $0 }
        var opened: [UUID] = []
        var ownRenames = 0
        let dialogs = ShownPersonModel(store: people.store) { _, _, _ in nil }
        let rows = ClassTableListRows(
            store: people.store, people: people.store.people, userName: "B11300000",
            dialogs: dialogs, openPenPal: { opened.append($0) }, renameOwn: { ownRenames += 1 }
        )
        #expect(pals.map { $0.listMark(ownSyncOff: true) } == [.paused, .paused, .paused, .paused])
        let window = try ClubScreensTests.show(rows, look: ClubScreensTests.looks[0], width: 402, height: 874)
        defer { window.isHidden = true }
        var found: UICollectionView?
        try await waitUntil {
            found = window.rootViewController?.view.descendants(ofType: UICollectionView.self).first
            return found?.numberOfItems(inSection: 0) == 6
        }
        let list = try #require(found)
        let coordinator = try #require(list.delegate as? ClassTableListRows.Coordinator)

        let day = read.shortDateString
        #expect((1...4).map { Self.label(of: Self.cell(list, $0, 0)) } == [
            "Live", "Paused, \(String(localized: "a11y_pen_pal_paused"))",
            "Frozen, \(String(format: String(localized: "a11y_pen_pal_frozen"), day))", "Never read",
        ])
        let live = try #require(Self.cell(list, 1, 0) as? ClassTableListCell)
        #expect(live.accessories.count == 2)
        #expect(live.accessories.last?.accessoryType == .reorder)
        #expect(Self.cell(list, 0, 2)?.accessories.map(\.accessoryType) == [.reorder])
        #expect(live.accessibilityTraits.contains(.button))
        #expect(live.accessibilityCustomActions?.map(\.name) == [
            Self.rename, String(localized: "class_table_list_section_long_press"), String(localized: "class_table_list_section_other"),
            String(localized: "pen_pal_end"),
        ])
        #expect(coordinator.deleteAction(at: IndexPath(item: 0, section: 0)) == nil)
        let remove = try #require(coordinator.deleteAction(at: IndexPath(item: 1, section: 0))?.actions.first)
        #expect(remove.accessibilityLabel == String(localized: "pen_pal_end"))
        remove.handler(remove, list) { _ in }
        #expect(dialogs.personInAlert?.id == pals[0].id)
        #expect(!dialogs.isDeletingPerson)
        #expect(people.store.people.contains { $0.id == pals[0].id })
        #expect(coordinator.deleteAction(at: IndexPath(item: 0, section: 2)) != nil)
        let detail = try #require(live.descendants(ofType: UIControl.self).first { !String(describing: type(of: $0)).contains("Reorder") })
        #expect((detail as? UIButton)?.preferredSymbolConfigurationForImage(in: .normal) == UIImage.SymbolConfiguration(textStyle: .body))
        detail.sendActions(for: .primaryActionTriggered)
        #expect(opened == [pals[0].id])
        opened = []
        list.delegate?.collectionView?(list, didSelectItemAt: IndexPath(item: 1, section: 0))
        #expect(opened == [pals[0].id])
        #expect(live.accessibilityActivate())
        #expect(opened == [pals[0].id, pals[0].id])
        let name = try #require((live.contentView as? UIListContentView)?.textLayoutGuide).layoutFrame
        let onName = live.contentView.convert(CGPoint(x: name.minX + 4, y: name.midY), to: live)
        #expect(live.isOnName(onName))
        #expect(!live.isOnName(CGPoint(x: live.bounds.midX, y: live.bounds.midY)))
        live.wasTouchedOnName = true
        list.delegate?.collectionView?(list, didSelectItemAt: IndexPath(item: 1, section: 0))
        #expect(opened.count == 2)
        #expect(dialogs.isRenamingPerson)
        #expect(dialogs.nicknameDraft == "Live")
        #expect(!live.wasTouchedOnName)
        let frozenRow = try #require(Self.cell(list, 3, 0) as? ClassTableListCell)
        let line = try #require((frozenRow.contentView as? UIListContentView)?.textLayoutGuide).layoutFrame
        let title = try #require((frozenRow.contentConfiguration as? UIListContentConfiguration)?.attributedText)
        let onDay = frozenRow.contentView.convert(CGPoint(x: line.minX + title.size().width - 4, y: line.midY), to: frozenRow)
        #expect(frozenRow.isOnName(frozenRow.contentView.convert(CGPoint(x: line.minX + 4, y: line.midY), to: frozenRow)))
        #expect(!frozenRow.isOnName(onDay))
        list.delegate?.collectionView?(list, didSelectItemAt: IndexPath(item: 0, section: 0))
        #expect(ownRenames == 1)
        #expect((Self.cell(list, 3, 0)?.contentConfiguration as? UIListContentConfiguration)?.attributedText?.string.hasSuffix(day) == true)
        window.saveSnapshot(as: "class-table-list-pen-pals-\(UIDevice.current.systemVersion)")
    }

    @Test("a swipe on someone offers delete, which asks the existing question before deleting")
    func swipeDeletes() async throws {
        let people = try Self.people(Folder())
        let shown = try await Self.show(people.store)
        defer { shown.window.isHidden = true }

        let swipe = try #require(shown.rows.deleteAction(at: IndexPath(item: 0, section: 1)))
        let delete = try #require(swipe.actions.first)
        #expect(swipe.actions.count == 1)
        #expect(delete.backgroundColor == .systemRed)
        #expect(delete.accessibilityLabel == String(localized: "class_table_remove"))
        let dialogs = try #require(shown.rows.parent?.dialogs)
        delete.handler(delete, shown.list) { _ in }

        #expect(dialogs.isDeletingPerson)
        #expect(dialogs.personInAlert?.id == people.hua)
        #expect(people.store.people.count == 3)
    }

    @Test("VoiceOver moves someone to each other placement by its title, and offers the delete")
    func voiceOverActions() async throws {
        let people = try Self.people(Folder())
        let shown = try await Self.show(people.store)
        defer { shown.window.isHidden = true }
        let hua = try #require(Self.cell(shown.list, 0, 1))

        let actions = try #require(hua.accessibilityCustomActions)
        #expect(actions.map(\.name) == [
            Self.rename,
            String(localized: "class_table_list_section_double_tap"),
            String(localized: "class_table_list_section_other"),
            String(localized: "class_table_remove"),
        ])
        #expect(hua.accessibilityTraits.contains(.button))
        let toOther = try #require(actions.dropFirst(2).first)
        #expect(toOther.actionHandler?(toOther) == true)

        #expect(Self.placements(people.store) == [.rotation: ["Ming"], .other: ["Lin", "Hua"]])
        try await waitUntil { Self.counts(shown.list) == [2, 0, 2] }
        try await waitUntil {
            Self.cell(shown.list, 1, 2)?.accessibilityCustomActions?.map(\.name) == [
                Self.rename,
                String(localized: "class_table_list_section_double_tap"),
                String(localized: "class_table_list_section_long_press"),
                String(localized: "class_table_remove"),
            ]
        }
    }

    /// Where a dragged row would be: the middle of a row, or under a section's header.
    private static func point(of item: Int, in section: Int, list: UICollectionView) throws -> CGPoint {
        let frame = try #require(list.layoutAttributesForItem(at: IndexPath(item: item, section: section))?.frame)
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    private static func underHeader(of section: Int, list: UICollectionView) throws -> CGPoint {
        let header = try #require(list.layoutAttributesForSupplementaryElement(
            ofKind: UICollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: section)
        )?.frame)
        return CGPoint(x: header.midX, y: header.maxY + 8)
    }

    private static func drag(_ from: IndexPath, to point: CGPoint, in list: UICollectionView) async throws {
        #expect(list.beginInteractiveMovementForItem(at: from))
        list.updateInteractiveMovementTargetPosition(point)
        try await Task.sleep(for: .milliseconds(100))
        list.endInteractiveMovement()
    }

    @Test("a drag reorders within a placement, moves between placements and into an empty one, and keeps you first")
    func dragsMovePeople() async throws {
        let folder = Folder()
        let people = try Self.people(folder, hua: .rotation)
        let shown = try await Self.show(people.store)
        defer { shown.window.isHidden = true }
        let list = shown.list
        #expect(Self.counts(list) == [3, 0, 1])

        try await Self.drag(IndexPath(item: 2, section: 0), to: try Self.underHeader(of: 1, list: list), in: list)
        try await waitUntil { Self.placements(people.store)[.longPressMenu] == ["Hua"] }
        #expect(Self.placements(people.store) == [.rotation: ["Ming"], .longPressMenu: ["Hua"], .other: ["Lin"]])

        try await Self.drag(IndexPath(item: 0, section: 2), to: try Self.point(of: 1, in: 0, list: list), in: list)
        try await waitUntil { Self.placements(people.store)[.other] == nil }
        #expect(Self.placements(people.store) == [.rotation: ["Lin", "Ming"], .longPressMenu: ["Hua"]])

        try await Self.drag(IndexPath(item: 2, section: 0), to: try Self.point(of: 0, in: 0, list: list), in: list)
        try await waitUntil { Self.placements(people.store)[.rotation] == ["Ming", "Lin"] }
        try await waitUntil { Self.counts(list) == [3, 1, 0] }
        #expect(Self.label(of: Self.cell(list, 0, 0)) == "B11300000")
        #expect(Self.label(of: Self.cell(list, 1, 0)) == "Ming")
        let saved = ImportedClassTableStore(fileURL: folder.file, signedInStudentId: { "B11300000" })
        #expect(Self.placements(saved) == [.rotation: ["Ming", "Lin"], .longPressMenu: ["Hua"]])
    }

    @Test("the list at both phone widths, in each look, with long nicknames", arguments: ClubScreensTests.looks, [CGFloat(375), 402])
    func snapshots(look: ClubScreensTests.Look, width: CGFloat) async throws {
        let names = ["Wolfeschlegelsteinhausenbergerdorff from the Club", "王小明的室友兼社團學長兼家教學生", "Lin"]
        let people = try Self.people(Folder(), names: names)
        let shown = try await Self.show(people.store, look: look, width: width)
        defer { shown.window.isHidden = true }
        try await Task.sleep(for: .milliseconds(400))
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        shown.window.saveSnapshot(as: "class-table-list-\(look.testDescription)-\(Int(width))-\(language)-\(UIDevice.current.systemVersion)")
        #expect(Self.counts(shown.list) == [2, 1, 1])
    }
}
#endif
