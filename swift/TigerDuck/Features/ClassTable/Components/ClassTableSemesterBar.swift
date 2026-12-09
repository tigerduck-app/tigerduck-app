import SwiftUI

struct ClassTableSemesterBar: View {
    @Bindable var viewModel: ClassTableViewModel

    @Environment(AppEnvironment.self) private var app
    @Environment(\.isUpdatingImportedClassTable) private var isUpdatingImport

    private var semester: Binding<String> {
        Binding(get: { viewModel.currentSemester },
                set: { viewModel.pickSemester($0, for: app.authService.session.currentSignIn) })
    }

    var body: some View {
        HStack {
            Picker(String(localized: "class_table_semester_picker_label"), selection: semester) {
                ForEach(viewModel.availableSemesters, id: \.self) { code in
                    Text(viewModel.displayLabel(for: code)).tag(code)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()

            Spacer()

            switcher
        }
        .padding(.horizontal)
    }

    @ViewBuilder
    private var switcher: some View {
        if viewModel.people.store.hasImportedClassTables {
            Menu {
                ClassTableSwitcherMenuItems(
                    store: viewModel.people.store,
                    userName: ClassTableSwitcherEntry.userName(studentId: app.authService.storedStudentId)
                )
            } label: {
                HStack(spacing: TigerDuckTheme.Spacing.xs) {
                    ownerLabel
                    if isUpdatingImport {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "chevron.up.chevron.down")
                            .imageScale(.small)
                    }
                }
                .font(TigerDuckTheme.Typography.body)
            }
            .menuOrder(.fixed)
            .accessibilityLabel(Text("a11y_class_table_switch"))
            .accessibilityValue(Text(ownerLabel.spoken))
        } else {
            ownerLabel
                .font(TigerDuckTheme.Typography.body)
                .foregroundStyle(Color.textSecondary)
        }
    }

    private var ownerLabel: ClassTableOwnerLabel {
        ClassTableOwnerLabel(
            owner: viewModel.shownPerson?.nickname ?? app.authService.storedStudentId,
            credits: String(format: String(localized: "class_table_total_credits_value"), viewModel.grid.totalCredits.creditsText),
            mark: viewModel.shownPerson?.listMark(ownSyncOff: false)
        )
    }
}

/// A class table the backend no longer serves is not the owner's current one, so its mark takes
/// the place of the credits it would add up to.
struct ClassTableOwnerLabel: View {
    let owner: String?
    let credits: String
    let mark: ClassTableListRows.Row.Mark?

    private var stale: ClassTableListRows.Row.Mark? { mark == .imported ? nil : mark }
    private var name: String? { owner.flatMap { $0.isEmpty ? nil : $0 } }

    var spoken: String {
        [name, stale?.spoken ?? credits].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        if let stale, let name {
            HStack(spacing: TigerDuckTheme.Spacing.xs) {
                Text(verbatim: "\(name) ·")
                Image(systemName: stale.symbol).imageScale(.small)
                if let day = stale.day { Text(verbatim: day).monospacedDigit() }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: spoken))
        } else {
            Text(verbatim: spoken)
        }
    }
}
