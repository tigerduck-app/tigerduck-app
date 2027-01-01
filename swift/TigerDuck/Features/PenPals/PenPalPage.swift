import SwiftUI

extension ImportedPerson.PenPal.Switch {
    var switchKey: LocalizedStringResource {
        switch self {
        case .latestClassTable: "pen_pal_switch_latest"
        case .pastClassTables: "pen_pal_switch_past"
        case .clubs: "pen_pal_switch_clubs"
        case .assignments: "pen_pal_switch_assignments"
        }
    }
}

private extension ImportedPerson.PenPal.Switch {
    var symbol: String {
        switch self {
        case .latestClassTable: "calendar.day.timeline.left"
        case .pastClassTables: "clock.arrow.circlepath"
        case .clubs: "person.3"
        case .assignments: "doc.text"
        }
    }
}

struct PenPalPage: View {
    let store: ImportedClassTableStore
    let id: UUID
    @State private var model: PenPalSwitchesModel
    @State private var dialogs: ShownPersonModel
    @State private var reports = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.hostWindow) private var hostWindow
    @Environment(AppEnvironment.self) private var app: AppEnvironment?

    init(store: ImportedClassTableStore, id: UUID, model: PenPalSwitchesModel? = nil) {
        self.store = store
        self.id = id
        _model = State(initialValue: model ?? PenPalSwitchesModel(changes: PenPalChanges(list: store)))
        _dialogs = State(initialValue: ShownPersonModel(store: store) { _, _, _ in nil })
    }

    private var person: ImportedPerson? { store.people.first { $0.id == id } }
    private var drawn: ImportedPerson? { store.drawn.first { $0.id == id } }

    private func identity(of person: ImportedPerson, _ penPal: ImportedPerson.PenPal) -> String {
        [penPal.name, person.studentId].compactMap { $0 }.filter { $0 != person.nickname }.joined(separator: "\n")
    }

    private func showClassTable() {
        hostWindow.closePresentations { isClosed in
            guard isClosed else { return }
            store.show(id)
            app?.router.pendingTab = .classTable
        }
    }

    var body: some View {
        @Bindable var model = model
        List {
            if let person, let penPal = person.penPal {
                Section {
                    VStack(spacing: 4) {
                        PenPalAvatar(
                            name: penPal.name, studentId: person.studentId ?? "", moodleUserId: penPal.moodleUserId,
                            size: 88, opensPicture: true
                        )
                        .padding(.bottom, TigerDuckTheme.Spacing.sm)
                        VStack(spacing: 4) {
                            Button { dialogs.startRenamingPerson(person) } label: {
                                EditableName(name: person.nickname).contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            Text(verbatim: identity(of: person, penPal))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityAction(named: Text("class_table_rename_title")) { dialogs.startRenamingPerson(person) }
                    }
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                    .listRowBackground(Color.clear)
                }
                if drawn != nil, penPal.mayRead(.classTable) {
                    Section {
                        Button(action: showClassTable) { Label("pen_pal_show_class_table", systemImage: "calendar") }
                    }
                }
                if let shared = SharedAssignments(of: drawn) {
                    PenPalAssignments(shared: shared) { SharedAssignments(of: self.drawn)?.current($0) }
                }
                Section(String(localized: "pen_pal_allow_section")) {
                    ForEach(ImportedPerson.PenPal.Switch.allCases, id: \.self) { shared in
                        Toggle(isOn: Binding(
                            get: { model.shown(penPal.iAllow)[shared] },
                            set: { model.set(shared, to: $0, of: id, from: penPal.iAllow, for: AccountSession.school.currentSignIn) }
                        )) {
                            Label { Text(shared.switchKey) } icon: { Image(systemName: shared.symbol).imageScale(.small).foregroundStyle(.tint) }
                        }
                    }
                    .disabled(model.isBusy)
                }
                Section {
                    Button(String(localized: "pen_pal_report")) { reports = true }
                    let end = String(localized: "pen_pal_end_since")
                    Button(String(format: end, penPal.pairedAt.fullDateString), role: .destructive) { model.asksToEnd = true }
                        .accessibilityLabel(String(format: end, penPal.pairedAt.spokenDate))
                        .disabled(model.isBusy)
                        .alert(
                            String(format: String(localized: "pen_pal_end_confirm"), person.nickname),
                            isPresented: $model.asksToEnd
                        ) {
                            Button(String(localized: "action_remove"), role: .destructive) {
                                model.end(person, for: AccountSession.school.currentSignIn)
                            }
                            Button(String(localized: "pen_pal_end_and_block"), role: .destructive) {
                                model.end(person, blocking: true, for: AccountSession.school.currentSignIn)
                            }
                            Button(String(localized: "action_cancel"), role: .cancel) {}
                        } message: {
                            Text(String(localized: "pen_pal_end_message"))
                        }
                }
            }
        }
        .modifier(ClassTablePersonDialogs(people: dialogs))
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $reports) {
            PenPalReportView(studentId: person?.studentId ?? "", name: person?.penPal?.name, signIn: AccountSession.school.currentSignIn)
        }
        .alert(String(localized: model.failure.titleKey), isPresented: $model.showsFailed) {
            Button(String(localized: "action_got_it"), role: .cancel) {}
        }
        .onChange(of: person == nil) { _, isGone in
            if isGone { dismiss() }
        }
    }
}

private struct EditableName: View {
    let name: String

    private var pencil: some View {
        Image(systemName: "pencil").font(.subheadline.weight(.black)).foregroundStyle(.secondary).accessibilityHidden(true)
    }

    var body: some View {
        HStack(spacing: 6) {
            pencil.hidden()
            Text(verbatim: name).font(.title2.bold())
            pencil
        }
    }
}

/// Home's rows, with what the pen pal shares.
private struct PenPalAssignments: View {
    let shared: SharedAssignments
    let current: (SharedAssignment) -> SharedAssignment?

    var body: some View {
        Section(String(localized: "pen_pal_assignments_title")) {
            if shared.listed.isEmpty {
                Label("pen_pal_assignments_empty", systemImage: "checkmark.circle").foregroundStyle(.secondary)
            }
            ForEach(shared.listed, id: \.assignmentId) { listed in
                if let assignment = shared.opened(listed) {
                    NavigationLink {
                        SharedAssignmentView(opened: assignment, current: current)
                    } label: {
                        TimelineView(.everyMinute) { _ in
                            UpcomingAssignmentRow(
                                assignment: listed, course: nil, now: AppClock.now(), policy: VisualStylePolicy(preset: .default)
                            )
                        }
                    }
                    .listRowBackground(
                        TimelineView(.everyMinute) { _ in
                            Color(.secondarySystemGroupedBackground)
                                .overlay { AssignmentRibbon(status: listed.status(now: AppClock.now())) }
                        }
                    )
                }
            }
        }
    }
}
