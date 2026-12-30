import SwiftUI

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
                person: person, isPaused: person.isPausedPenPal(ownSyncOff: store.listsPenPalsAsPaused),
                rename: { dialogs.startRenamingPerson(person) }, remove: { dialogs.startEndingPenPal(person) },
                open: { opened = person.id }
            )
            .swipeActions {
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
            if penPals.isEmpty { EmptyStateView(icon: "person.2", title: String(localized: "pen_pal_list_empty")) }
        }
        // A list without rows turns white.
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(String(localized: "pen_pal_list_title"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $opened) { PenPalSwitchesView(store: store, id: $0) }
        .modifier(ClassTablePersonDialogs(people: dialogs))
    }
}

private struct PenPalRow: View {
    let person: ImportedPerson
    let isPaused: Bool
    let rename: () -> Void
    let remove: () -> Void
    let open: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var allowed: [ImportedPerson.PenPal.Switch] {
        ImportedPerson.PenPal.Switch.allCases.filter { person.penPal?.iAllow[$0] == true }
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
            HStack(spacing: 0) {
                Button(action: open) {
                    HStack(spacing: TigerDuckTheme.Spacing.sm) {
                        if isPaused {
                            Image(systemName: PausedPenPalMark.symbol)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .padding(.leading, TigerDuckTheme.Spacing.xs)
                        }
                        Spacer(minLength: TigerDuckTheme.Spacing.md)
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(.rect)
                }
                HStack(spacing: TigerDuckTheme.Spacing.sm) {
                    ForEach(ImportedPerson.PenPal.Switch.allCases, id: \.self) { shared in
                        PenPalSharedIcon(
                            shared: shared, isAllowed: allowed.contains(shared),
                            open: dynamicTypeSize.isAccessibilitySize ? open : nil
                        )
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text([person.nickname, isPaused ? PausedPenPalMark.spoken : nil].compactMap(\.self).joined(separator: ", ")))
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

private struct PenPalSharedIcon: View {
    let shared: ImportedPerson.PenPal.Switch
    let isAllowed: Bool
    /// Taken in place of showing the name where the icons fill the row.
    let open: (() -> Void)?

    @State private var showsName = false
    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 30

    var body: some View {
        Button { if let open { open() } else { showsName = true } } label: {
            Image(systemName: shared.symbol)
                .foregroundStyle(isAllowed ? AnyShapeStyle(.tint) : AnyShapeStyle(Color(uiColor: .systemGray3)))
                .frame(width: width)
                .contentShape(TouchArea(width: width + TigerDuckTheme.Spacing.sm))
        }
        .accessibilityHidden(true)
        .popover(isPresented: $showsName, arrowEdge: .bottom) {
            Text(String(localized: shared.switchKey))
                .font(.subheadline)
                .padding(.horizontal, TigerDuckTheme.Spacing.lg)
                .padding(.vertical, TigerDuckTheme.Spacing.md)
                .presentationCompactAdaptation(.popover)
                .task {
                    try? await AppClock.sleep(until: ContinuousClock.now + .seconds(2))
                    if !Task.isCancelled { showsName = false }
                }
        }
    }
}

private extension ImportedPerson.PenPal.Switch {
    var symbol: String {
        switch self {
        case .latestClassTable: "calendar.day.timeline.left"
        case .pastClassTables: "clock.arrow.circlepath"
        case .clubs: AppFeature.clubs.iconName
        case .assignments: "doc.text"
        }
    }
}
