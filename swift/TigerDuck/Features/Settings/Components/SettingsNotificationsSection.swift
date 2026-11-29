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
                NotificationPermissionSettingsView()
            }
            .settingsRow(.notificationPermissions)
            NavigationLink(SettingsRow.liveActivity.label) {
                AppDestination { LiveActivitySettingsView(store: $0.liveActivity.preferences) }
            }
            .settingsRow(.liveActivity)
            NavigationLink(SettingsRow.assignmentReminders.label) {
                AppDestination { AssignmentReminderSettingsView(store: $0.liveActivity.preferences) }
            }
            .settingsRow(.assignmentReminders)
            NavigationLink(SettingsRow.classReminders.label) {
                AppDestination { ClassReminderSettingsView(store: $0.liveActivity.preferences) }
            }
            .settingsRow(.classReminders)
            NavigationLink(SettingsRow.bulletinPush.label) {
                BulletinPushDestination { BulletinNotificationSettingsView(taxonomy: .shared) }
            }
            .settingsRow(.bulletinPush)
            if SettingsRow.mailNotifications.isShown(in: state) {
                NavigationLink(SettingsRow.mailNotifications.label) {
                    MailNotificationSettingsView()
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
