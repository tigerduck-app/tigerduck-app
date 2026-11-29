import SwiftUI

struct SettingsNotificationsSection: View {
    let isAuthorized: Bool

    @Environment(\.settingsState) private var state

    var body: some View {
        Section(String(localized: "settings_section_notifications")) {
            if !isAuthorized {
                Button(action: SettingsList.openSystemSettings) {
                    Label(
                        String(localized: "settings_notifications_disabled_warning"),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(.orange)
                }
            }
            NavigationLink(SettingsRow.notificationPermissions.label) {
                SettingsDestination.notificationPermissions.view
            }
            .settingsRow(.notificationPermissions)
            NavigationLink(SettingsRow.liveActivity.label) {
                SettingsDestination.liveActivity.view
            }
            .settingsRow(.liveActivity)
            NavigationLink(SettingsRow.assignmentReminders.label) {
                SettingsDestination.assignmentReminders.view
            }
            .settingsRow(.assignmentReminders)
            NavigationLink(SettingsRow.classReminders.label) {
                SettingsDestination.classReminders.view
            }
            .settingsRow(.classReminders)
            NavigationLink(SettingsRow.bulletinPush.label) {
                BulletinNotificationSettingsView(taxonomy: .shared)
            }
            .settingsRow(.bulletinPush)
            if SettingsRow.mailNotifications.isShown(in: state) {
                NavigationLink(SettingsRow.mailNotifications.label) {
                    SettingsDestination.mailNotifications.view
                }
                .settingsRow(.mailNotifications)
            }
            NavigationLink(SettingsRow.moodleNotifications.label) {
                AppDestination { app in
                    MoodleNotificationSettingsView(settings: MoodleNotificationSettings(
                        signIn: app.authService.session.currentSignIn,
                        api: .live(chinese: !LanguageManager.isCurrentLanguageNonChinese(
                            appLanguage: app.preferences.appLanguage
                        ))
                    ), account: app.authService.session)
                }
            }
            .settingsRow(.moodleNotifications)
        }
    }
}
