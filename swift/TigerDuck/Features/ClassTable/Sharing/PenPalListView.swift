import SwiftUI

/// Every pen pal by nickname, with what each may see.
struct PenPalListView: View {
    let store: ImportedClassTableStore
    @State private var dialogs: ShownPersonModel
    @State private var opened: UUID?

    init(store: ImportedClassTableStore) {
        self.store = store
        _dialogs = State(initialValue: ShownPersonModel(store: store) { _, _, _ in nil })
    }

    static func penPals(in people: [ImportedPerson]) -> [ImportedPerson] {
        people.filter { $0.penPal != nil }.sorted { $0.nickname.localizedStandardCompare($1.nickname) == .orderedAscending }
    }

    var body: some View {
        let penPals = Self.penPals(in: store.people)
        List(penPals) { person in
            PenPalRow(
                person: person, mark: person.listMark(ownSyncOff: store.listsPenPalsAsPaused),
                rename: { dialogs.startRenamingPerson(person) }, remove: { dialogs.startEndingPenPal(person) },
                open: { opened = person.id }
            )
            .swipeActions(allowsFullSwipe: false) {
                Button { dialogs.startEndingPenPal(person) } label: {
                    Label { Text(String(localized: "pen_pal_end")) } icon: {
                        Image(systemName: "minus.circle").environment(\.symbolVariants, .none)
                    }
                    .labelStyle(.iconOnly)
                }
                .tint(.red)
            }
        }
        .overlay {
            if penPals.isEmpty { ContentUnavailableView(String(localized: "pen_pal_list_empty"), systemImage: "person.2") }
        }
        .navigationTitle(String(localized: "pen_pal_list_title"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $opened) { PenPalSwitchesView(store: store, id: $0) }
        .modifier(ClassTablePersonDialogs(people: dialogs))
    }
}

private struct PenPalRow: View {
    let person: ImportedPerson
    let mark: ClassTableListRows.Row.Mark?
    let rename: () -> Void
    let remove: () -> Void
    let open: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 30

    private var allowed: [ImportedPerson.PenPal.Shared] {
        ImportedPerson.PenPal.Shared.allCases.filter { person.penPal?.iAllow[$0] == true }
    }

    var body: some View {
        let row = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: TigerDuckTheme.Spacing.sm)) : AnyLayout(HStackLayout(spacing: 0))
        row {
            Button(action: rename) {
                Text(person.nickname)
                    .foregroundStyle(Color.primary)
                    .frame(maxHeight: .infinity)
                    .contentShape(.rect)
            }
            .layoutPriority(1)
            Button(action: open) {
                HStack(spacing: TigerDuckTheme.Spacing.sm) {
                    if let mark {
                        Text("\(Image(systemName: mark.symbol)) \(mark.day ?? "")")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.leading, TigerDuckTheme.Spacing.xs)
                    }
                    Spacer(minLength: TigerDuckTheme.Spacing.md)
                    ForEach(ImportedPerson.PenPal.Shared.allCases, id: \.self) { shared in
                        Image(systemName: shared.symbol)
                            .foregroundStyle(allowed.contains(shared) ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(uiColor: .systemGray3)))
                            .frame(width: iconWidth)
                    }
                }
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text([person.nickname, mark?.spoken].compactMap(\.self).joined(separator: ", ")))
        .accessibilityValue(Text(
            allowed.isEmpty ? "" : ([String(localized: "pen_pal_allow_section")] + allowed.map { String(localized: $0.switchKey) })
                .joined(separator: ", ")
        ))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
        .accessibilityAction(named: Text(String(localized: "class_table_rename_title")), rename)
        // iOS 26 puts the row's swipe action on no accessibility element.
        .accessibilityAction(named: Text(String(localized: "pen_pal_end")), remove)
    }
}

private extension ImportedPerson.PenPal.Shared {
    var symbol: String {
        switch self {
        case .classTable: AppFeature.classTable.iconName
        case .clubs: AppFeature.clubs.iconName
        case .assignments: "doc.text"
        }
    }
}
