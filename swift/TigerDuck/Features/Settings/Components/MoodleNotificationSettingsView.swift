import SwiftUI

struct MoodleNotificationSettingsView: View {
    @State private var settings: MoodleNotificationSettings
    private let account: AccountSession

    @Environment(\.dismiss) private var dismiss

    init(settings: MoodleNotificationSettings, account: AccountSession) {
        _settings = State(initialValue: settings)
        self.account = account
    }

    var body: some View {
        Group {
            if let matrix = settings.matrix {
                list(matrix).revealsAfterLoading()
            } else {
                MoodleFirstLoadView(failure: settings.loadFailure) { await settings.load() }
            }
        }
        .loadingReveal()
        .navigationTitle(String(localized: "moodle_notification_settings_title"))
        .inlineNavigationTitle()
        .toastHost()
        .task(id: account.currentSignIn) { await settings.load() }
        .onChange(of: settings.signInEnded) { if settings.signInEnded { dismiss() } }
        .alert(settings.saveFailure ?? "", isPresented: Binding(
            get: { settings.saveFailure != nil },
            set: { if !$0 { settings.saveFailure = nil } }
        )) {}
    }

    private func list(_ matrix: MoodleNotificationMatrix) -> some View {
        List {
            Section {
                Picker(String(localized: "moodle_notification_settings_title"), selection: $settings.method) {
                    ForEach(matrix.methods) { Text($0.name).tag($0.id) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            ForEach(matrix.components) { component in
                Section(component.name) {
                    ForEach(component.preferences) { preference in
                        Toggle(preference.name, isOn: Binding(
                            get: { settings.isOn(preference) },
                            set: { settings.set($0, for: preference.key) }
                        ))
                        .disabled(!settings.canChange(preference))
                    }
                }
            }
        }
    }
}
