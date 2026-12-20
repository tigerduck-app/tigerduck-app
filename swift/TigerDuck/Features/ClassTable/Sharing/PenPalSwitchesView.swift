import SwiftUI

extension ImportedPerson.PenPal.Shared {
    var switchKey: LocalizedStringResource {
        switch self {
        case .classTable: "pen_pal_switch_live"
        case .clubs: "pen_pal_switch_clubs"
        case .assignments: "pen_pal_switch_assignments"
        }
    }
}

struct PenPalSwitchesView: View {
    let store: ImportedClassTableStore
    let id: UUID
    @State private var model: PenPalSwitchesModel
    @Environment(\.dismiss) private var dismiss

    init(store: ImportedClassTableStore, id: UUID, model: PenPalSwitchesModel? = nil) {
        self.store = store
        self.id = id
        _model = State(initialValue: model ?? PenPalSwitchesModel(changes: PenPalChanges(list: store)))
    }

    private var person: ImportedPerson? { store.people.first { $0.id == id } }

    var body: some View {
        @Bindable var model = model
        List {
            if let person, let penPal = person.penPal {
                Section {
                    VStack(spacing: 4) {
                        Text(verbatim: penPal.name ?? person.studentId ?? "")
                            .font(.title2.bold())
                        if penPal.name != nil, let studentId = person.studentId {
                            Text(verbatim: studentId)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                    .accessibilityElement(children: .combine)
                    .listRowBackground(Color.clear)
                }
                Section(String(localized: "pen_pal_allow_section")) {
                    ForEach(ImportedPerson.PenPal.Shared.allCases, id: \.self) { shared in
                        Toggle(String(localized: shared.switchKey), isOn: Binding(
                            get: { model.shown(penPal.iAllow)[shared] },
                            set: { model.set(shared, to: $0, of: id, from: penPal.iAllow, for: AccountSession.school.currentSignIn) }
                        ))
                    }
                    .disabled(model.isBusy)
                }
                Section {
                    Button(String(localized: "pen_pal_end"), role: .destructive) { model.asksToEnd = true }
                        .frame(maxWidth: .infinity)
                        .disabled(model.isBusy)
                        .confirmationDialog(
                            String(format: String(localized: "pen_pal_end_confirm"), person.nickname),
                            isPresented: $model.asksToEnd, titleVisibility: .visible
                        ) {
                            Button(String(localized: "action_remove"), role: .destructive) {
                                model.end(id, for: AccountSession.school.currentSignIn)
                            }
                            Button(String(localized: "action_cancel"), role: .cancel) {}
                        } message: {
                            Text(String(localized: "pen_pal_end_message"))
                        }
                }
            }
        }
        .navigationTitle(person?.nickname ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .alert(String(localized: model.failure?.titleKey ?? "error_network_unavailable"), isPresented: $model.showsFailed) {
            Button(String(localized: "action_confirm"), role: .cancel) {}
        }
        .onChange(of: person == nil) { _, isGone in
            if isGone { dismiss() }
        }
    }
}
