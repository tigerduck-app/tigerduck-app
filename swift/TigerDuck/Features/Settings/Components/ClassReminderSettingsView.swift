import SwiftUI

struct ClassReminderSettingsView: View {
    @Bindable var store: LiveActivityPreferencesStore
    @Environment(AppEnvironment.self) private var app

    var body: some View {
        Form {
            Section {
                Toggle(String(localized: "settings_class_reminder"), isOn: $store.isClassReminderEnabled)
            } footer: {
                Text(String(localized: "settings_class_reminder_footer"))
            }

            Section {
                let leadTime = String(localized: "settings_class_reminder_lead_time")
                Picker(leadTime, selection: $store.classReminderLeadMinutes) {
                    ForEach(LiveActivityPreferencesStore.classReminderLeadChoices) { offset in
                        Text(offset.label).tag(Int(offset.timeInterval / 60))
                    }
                }
                // The Form default, `.menu`, clips a label that wraps; see SettingsView.
                .pickerStyle(.navigationLink)
                .settingsItem(leadTime)
            }
            .disabled(!store.isClassReminderEnabled)
        }
        .navigationTitle(String(localized: "settings_class_reminder"))
        .task {
            app.notificationSettings.reconcile()
            await app.liveActivity.requestNotificationAuthorization()
        }
    }
}
