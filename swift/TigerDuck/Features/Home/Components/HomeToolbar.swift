import SwiftUI

struct HomeToolbar: ToolbarContent {
    let reminders: LiveActivityPreferencesStore
    var pull: PullRefresh? = nil
    let onEdit: () -> Void

    var body: some ToolbarContent {
        HeaderToolbarItem {
            SyncStatusDot(servers: [.moodle, .backend], lastSynced: .schoolData, pull: pull)
        }
        HeaderToolbarItem {
            PageMenuButton(page: .home, accessibilityLabel: String(localized: "home_more_actions")) {
                Button { onEdit() } label: {
                    Label(String(localized: "home_edit"), systemImage: "pencil")
                }
                Section { HomeMenuToggles(reminders: reminders) }
                Section { PageSettingsButton() }
            }
        }
    }
}

private struct HomeMenuToggles: View {
    @Bindable var reminders: LiveActivityPreferencesStore
    @Environment(AppPreferences.self) private var preferences
    @Environment(AppEnvironment.self) private var app: AppEnvironment?

    var body: some View {
        HomeDisplayToggles(preferences: preferences)
        PageMenuToggle(row: .assignmentReminders, isOn: $reminders.isAssignmentReminderEnabled) {
            Task { await app?.liveActivity.requestNotificationAuthorization() }
        }
        PageMenuToggle(row: .liveActivity, isOn: $reminders.isLiveActivityEnabled)
    }
}
