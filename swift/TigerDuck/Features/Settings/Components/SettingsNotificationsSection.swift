import Defaults
import SwiftUI

struct SettingsNotificationsSection: View {
    let isAuthorized: Bool
    let open: (SettingsDestination) -> Void

    @Environment(\.settingsState) private var state
    @Environment(\.turnOnWithSync) private var turnOnWithSync
    @Default(.inboxNotifications) private var tellsInboxNews

    var body: some View {
        Section(String(localized: "settings_section_notifications")) {
            if !isAuthorized {
                Button(action: SettingsList.openSystemSettings) {
                    Label(
                        String(localized: "settings_notifications_disabled_warning"),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(TigerDuckTheme.Tint.orange)
                }
            }
            NavigationLink(SettingsRow.notificationPermissions.label) {
                SettingsDestination.notificationPermissions.view
            }
            .settingsRow(.notificationPermissions)
            syncedLink(.liveActivity, .liveActivity, to: .liveActivity)
            syncedLink(.assignmentReminders, .assignmentReminders, to: .assignmentReminders)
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
                        api: .serving(app.authService.session.currentSignIn, chinese: !LanguageManager.isCurrentLanguageNonChinese(
                            appLanguage: app.preferences.appLanguage
                        ))
                    ), account: app.authService.session)
                }
            }
            .settingsRow(.moodleNotifications)
            Toggle(SettingsRow.inboxNotifications.label, isOn: state.school.isSignedIn ? $tellsInboxNews : .constant(false))
                .settingsRow(.inboxNotifications)
                .onChange(of: tellsInboxNews) {
                    BackgroundRefresh.update()
                    if tellsInboxNews { Task { await NotificationPermission.requestIfNeeded() } }
                }
            PenPalNotificationsToggle(isSignedIn: state.school.isSignedIn)
                .settingsRow(.penPalNotifications)
        }
    }

    @ViewBuilder
    private func syncedLink(_ row: SettingsRow, _ feature: SyncedFeature, to destination: SettingsDestination) -> some View {
        if row.closedReason(in: state) == nil, !feature.missing(in: state).isEmpty {
            Button { turnOnWithSync(feature) { open(destination) } } label: {
                HStack {
                    Text(row.label).foregroundStyle(Color.primary)
                    Spacer()
                    ButtonDisclosureIndicator()
                }
            }
            .settingsRow(row)
        } else {
            NavigationLink(row.label) { destination.view }
                .settingsRow(row)
        }
    }
}

/// The backend sends the pushes, so the switch moves only once it took the change.
private struct PenPalNotificationsToggle: View {
    let isSignedIn: Bool

    @Environment(AppEnvironment.self) private var app: AppEnvironment?
    @Default(.penPalPushEnabled) private var isOn
    @State private var sending: Bool?
    @State private var failureKey: LocalizedStringResource?

    var body: some View {
        Toggle(SettingsRow.penPalNotifications.label, isOn: Binding(
            get: { isSignedIn && (sending ?? isOn) },
            set: { send($0) }
        ))
        .disabled(sending != nil)
        .penPalFailure($failureKey)
    }

    private func send(_ wanted: Bool) {
        guard sending == nil, let pushes = app?.pushSchedule else { return }
        sending = wanted
        Task {
            if wanted { await NotificationPermission.requestIfNeeded() }
            do { try await pushes.update(.penPal, wanted) } catch { failureKey = "error_network_unavailable" }
            sending = nil
        }
    }
}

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
