import SwiftUI
import UIKit

/// SwiftUI's `List` moves a row only within its own `ForEach`, so the rows are a collection view
/// list, whose reordering crosses sections.
struct ClassTableListView: View {
    let store: ImportedClassTableStore
    let userName: String
    let preferences: PenPalPreferences
    @State private var dialogs: ShownPersonModel
    @State private var openPenPal: UUID?
    @State private var pictures = PenPalPictures()
    @State private var isRenamingOwn = false
    @State private var ownDraft = ""
    @State private var renamingFor = AccountSession.school.currentSignIn
    @Environment(AppEnvironment.self) private var app: AppEnvironment?

    init(store: ImportedClassTableStore, userName: String, preferences: PenPalPreferences = .shared) {
        self.store = store
        self.userName = userName
        self.preferences = preferences
        _dialogs = State(initialValue: ShownPersonModel(store: store) { _, _, _ in nil })
    }

    var body: some View {
        ClassTableListRows(
            store: store, people: store.people, pausesPenPals: store.listsPenPalsAsPaused,
            userName: preferences.ownName(or: userName), dialogs: dialogs,
            openPenPal: { openPenPal = $0 },
            renameOwn: {
                ownDraft = preferences.ownNickname
                renamingFor = AccountSession.school.currentSignIn
                isRenamingOwn = true
            }
        )
        .ignoresSafeArea()
        .navigationTitle(String(localized: "class_table_list_title"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $openPenPal) { id in
            PenPalPage(store: store, id: id)
                .environment(pictures)
                .task { if let app { await pictures.connect(app.authService, for: AccountSession.school.currentSignIn) } }
        }
        .modifier(ClassTablePersonDialogs(people: dialogs))
        .alert(String(localized: "class_table_rename_title"), isPresented: $isRenamingOwn) {
            TextField(userName, text: $ownDraft)
            Button(String(localized: "action_save")) {
                preferences.setOwnNickname(ownDraft.trimmingCharacters(in: .whitespacesAndNewlines), for: renamingFor)
            }
            Button(String(localized: "action_cancel"), role: .cancel) {}
        }
    }
}

struct ClassTableListRows: UIViewRepresentable {
    let store: ImportedClassTableStore
    let people: [ImportedPerson]
    var pausesPenPals = false
    let userName: String
    let dialogs: ShownPersonModel
    var openPenPal: (UUID) -> Void = { _ in }
    var renameOwn: () -> Void = {}

    /// The user's own row has no id.
    nonisolated struct Row: Hashable {
        let id: UUID?
        let name: String
        var isPaused = false
        var isPenPal = false

        var penPal: UUID? { isPenPal ? id : nil }
    }

    typealias Snapshot = NSDiffableDataSourceSnapshot<ImportedPerson.Placement, Row>

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UICollectionView {
        let coordinator = context.coordinator
        var configuration = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
        configuration.headerMode = .supplementary
        configuration.trailingSwipeActionsConfigurationProvider = { [weak coordinator] in coordinator?.deleteAction(at: $0) }
        let layout = Layout { _, environment in NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment) }
        let view = UICollectionView(frame: .zero, collectionViewLayout: layout)
        view.delegate = coordinator
        coordinator.connect(view)
        return view
    }

    func updateUIView(_ view: UICollectionView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.show(animated: view.window != nil)
    }

    /// A list layout aims a row only at other rows, so a section with none would take no row; a
    /// row moved between such a section's header and the next one goes into it.
    final class Layout: UICollectionViewCompositionalLayout {
        override func targetIndexPath(forInteractivelyMovingItem previousIndexPath: IndexPath, withPosition given: CGPoint) -> IndexPath {
            guard let view = collectionView else {
                return super.targetIndexPath(forInteractivelyMovingItem: previousIndexPath, withPosition: given)
            }
            // Once a row has left its section, the list hands an x of 0, beside the inset rows.
            let position = CGPoint(x: view.bounds.midX, y: given.y)
            let tops = (0..<view.numberOfSections).map { section in
                layoutAttributesForSupplementaryView(
                    ofKind: UICollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: section)
                )?.frame.minY ?? .infinity
            }
            let empty = tops.indices.first { section in
                let next = tops.indices.contains(section + 1) ? tops[section + 1] : .infinity
                return view.numberOfItems(inSection: section) == 0 && position.y >= tops[section] && position.y < next
            }
            return empty.map { IndexPath(item: 0, section: $0) }
                ?? super.targetIndexPath(forInteractivelyMovingItem: previousIndexPath, withPosition: position)
        }
    }

    final class Coordinator: NSObject, UICollectionViewDelegate {
        var parent: ClassTableListRows?
        private var dataSource: UICollectionViewDiffableDataSource<ImportedPerson.Placement, Row>?

        func connect(_ view: UICollectionView) {
            let cells = UICollectionView.CellRegistration<ClassTableListCell, Row> { [weak self] cell, _, row in
                var content = cell.defaultContentConfiguration()
                content.attributedText = row.title(font: content.textProperties.font, traits: cell.traitCollection)
                cell.contentConfiguration = content
                let open: UICellAccessory? = row.penPal.map { id in Self.detailButton { self?.parent?.openPenPal(id) } }
                let reorder = UICellAccessory.reorder(displayed: .always, options: .init(showsVerticalSeparator: false))
                cell.accessories = [open, row.id == nil ? nil : reorder].compactMap(\.self)
                cell.nameLength = (row.name as NSString).length
                cell.activate = { self?.tapped(row, onName: false) }
                cell.accessibilityLabel = [row.name, row.isPaused ? PausedPenPalMark.spoken : nil].compactMap(\.self).joined(separator: ", ")
                cell.accessibilityTraits = .button
                cell.accessibilityCustomActions = self?.actions(for: row.id) ?? []
            }
            let headers = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
                elementKind: UICollectionView.elementKindSectionHeader
            ) { [weak self] header, _, indexPath in
                guard let placement = self?.dataSource?.sectionIdentifier(for: indexPath.section) else { return }
                var content = header.defaultContentConfiguration()
                content.text = String(localized: placement.titleKey)
                header.contentConfiguration = content
            }
            let dataSource = UICollectionViewDiffableDataSource<ImportedPerson.Placement, Row>(collectionView: view) {
                $0.dequeueConfiguredReusableCell(using: cells, for: $1, item: $2)
            }
            dataSource.supplementaryViewProvider = { $0.dequeueConfiguredReusableSupplementary(using: headers, for: $2) }
            dataSource.reorderingHandlers.canReorderItem = { $0.id != nil }
            dataSource.reorderingHandlers.didReorder = { [weak self] in self?.reordered($0) }
            self.dataSource = dataSource
        }

        func show(animated: Bool) {
            guard let parent else { return }
            var snapshot = Snapshot()
            snapshot.appendSections(ImportedPerson.Placement.allCases)
            snapshot.appendItems([Row(id: nil, name: parent.userName)], toSection: .rotation)
            for person in parent.people {
                let row = Row(id: person.id, name: person.nickname, isPaused: person.isPausedPenPal(ownSyncOff: parent.pausesPenPals), isPenPal: person.penPal != nil)
                snapshot.appendItems([row], toSection: person.placement)
            }
            // A row's VoiceOver actions name the placements it is not in.
            snapshot.reconfigureItems(snapshot.itemIdentifiers)
            dataSource?.apply(snapshot, animatingDifferences: animated)
        }

        private func reordered(_ transaction: NSDiffableDataSourceTransaction<ImportedPerson.Placement, Row>) {
            for section in transaction.sectionTransactions {
                guard case .insert(_, let row, _)? = section.difference.insertions.first, let id = row.id else { continue }
                let next = section.finalSnapshot.items.drop { $0 != row }.dropFirst().first?.id
                move(id, to: section.sectionIdentifier, before: next)
                return
            }
        }

        private func move(_ id: UUID, to placement: ImportedPerson.Placement, before next: UUID?) {
            guard let parent else { return }
            let change = parent.store.move(id, to: placement, before: next, for: AccountSession.school.currentSignIn)
            if change == .failed { parent.dialogs.failures.showsSaveFailed = true }
            if change != .saved { show(animated: true) }
        }

        /// The system's detail accessory has no size option and draws larger than the row's text.
        private static func detailButton(_ open: @escaping () -> Void) -> UICellAccessory {
            let button = UIButton(type: .system)
            button.setImage(UIImage(systemName: "info.circle"), for: .normal)
            button.setPreferredSymbolConfiguration(UIImage.SymbolConfiguration(textStyle: .body), forImageIn: .normal)
            button.addAction(UIAction { _ in open() }, for: .primaryActionTriggered)
            button.sizeToFit()
            return .customView(configuration: .init(
                customView: button, placement: .trailing(displayed: .always, at: UICellAccessory.Placement.position(before: .reorder()))
            ))
        }

        private func person(_ id: UUID?) -> ImportedPerson? {
            parent?.people.first { $0.id == id }
        }

        private func rename(_ id: UUID?) {
            if let person = person(id) {
                parent?.dialogs.startRenamingPerson(person)
            } else if id == nil {
                parent?.renameOwn()
            }
        }

        func deleteAction(at indexPath: IndexPath) -> UISwipeActionsConfiguration? {
            guard let person = person(dataSource?.itemIdentifier(for: indexPath)?.id) else { return nil }
            let delete = UIContextualAction(style: .normal, title: nil) { [weak self] _, _, done in
                self?.askToRemove(person)
                done(true)
            }
            delete.image = UIImage(systemName: "minus.circle")
            delete.backgroundColor = .systemRed
            delete.accessibilityLabel = String(localized: Self.removeKey(of: person))
            return UISwipeActionsConfiguration(actions: [delete])
        }

        private static func removeKey(of person: ImportedPerson) -> LocalizedStringResource {
            person.penPal == nil ? "class_table_remove" : "pen_pal_end"
        }

        private func askToRemove(_ person: ImportedPerson) {
            if person.penPal == nil {
                parent?.dialogs.startDeletingPerson(person)
            } else {
                parent?.dialogs.startEndingPenPal(person)
            }
        }

        func actions(for id: UUID?) -> [UIAccessibilityCustomAction] {
            let rename = UIAccessibilityCustomAction(name: String(localized: "class_table_rename_title")) { [weak self] _ in
                self?.rename(id)
                return true
            }
            guard let id, let person = person(id) else { return [rename] }
            let moves = ImportedPerson.Placement.allCases.filter { $0 != person.placement }.map { target in
                UIAccessibilityCustomAction(name: String(localized: target.titleKey)) { [weak self] _ in
                    self?.move(id, to: target, before: nil)
                    return true
                }
            }
            let delete = UIAccessibilityCustomAction(name: String(localized: Self.removeKey(of: person))) { [weak self] _ in
                guard let person = self?.person(id) else { return false }
                self?.askToRemove(person)
                return true
            }
            return [rename] + moves + [delete]
        }

        /// The user's row stays first in the rotation.
        func collectionView(
            _ collectionView: UICollectionView,
            targetIndexPathForMoveOfItemFromOriginalIndexPath originalIndexPath: IndexPath,
            atCurrentIndexPath currentIndexPath: IndexPath,
            toProposedIndexPath proposedIndexPath: IndexPath
        ) -> IndexPath {
            let isAboveUser = proposedIndexPath.item == 0
                && dataSource?.sectionIdentifier(for: proposedIndexPath.section) == .rotation
            return isAboveUser ? IndexPath(item: 1, section: proposedIndexPath.section) : proposedIndexPath
        }

        func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
            collectionView.deselectItem(at: indexPath, animated: true)
            guard let row = dataSource?.itemIdentifier(for: indexPath) else { return }
            tapped(row, onName: (collectionView.cellForItem(at: indexPath) as? ClassTableListCell)?.takeTouchOnName() ?? false)
        }

        func tapped(_ row: Row, onName: Bool) {
            if let penPal = row.penPal, !onName {
                parent?.openPenPal(penPal)
            } else {
                rename(row.id)
            }
        }
    }
}

final class ClassTableListCell: UICollectionViewListCell {
    private static let nameSlop: CGFloat = 8

    var activate: () -> Void = {}
    var nameLength = 0
    var wasTouchedOnName = false

    func isOnName(_ point: CGPoint) -> Bool {
        guard let content = contentView as? UIListContentView, let guide = content.textLayoutGuide,
              let title = (contentConfiguration as? UIListContentConfiguration)?.attributedText
        else { return false }
        let name = title.attributedSubstring(from: NSRange(location: 0, length: min(nameLength, title.length)))
        let line = content.convert(guide.layoutFrame, to: self)
        return point.x <= line.minX + min(line.width, name.size().width.rounded(.up)) + Self.nameSlop
    }

    func takeTouchOnName() -> Bool {
        defer { wasTouchedOnName = false }
        return wasTouchedOnName
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        wasTouchedOnName = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        wasTouchedOnName = touches.first.map { isOnName($0.location(in: self)) } ?? false
        super.touchesBegan(touches, with: event)
    }

    /// VoiceOver activates a row at its middle, which is on a long name and beside a short one.
    override func accessibilityActivate() -> Bool {
        activate()
        return true
    }
}

