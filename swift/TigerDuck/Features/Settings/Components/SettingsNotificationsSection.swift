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
                BulletinPushDestination { BulletinNotificationSettingsView(taxonomy: .shared) }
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

/// The page stays open when the school sign-in ends, which only dims the row that opened it.
struct BulletinPushDestination<Settings: View>: View {
    @ViewBuilder let settings: () -> Settings
    @Environment(\.settingsState) private var state

    var body: some View {
        if let reason = SettingsRow.bulletinPush.closedReason(in: state) {
            List {
                BulletinPushSection(
                    pushEnabled: false, authStatus: .notDetermined, isAskingPermission: false,
                    isDisablingPush: false, pushUpdateFailed: false, onEnable: {}, onDisable: {},
                    enableClosedReason: reason
                )
            }
            .listStyle(.insetGrouped)
            .navigationTitle(SettingsRow.bulletinPush.label)
            .navigationBarTitleDisplayMode(.inline)
        } else {
            settings()
        }
    }
}
