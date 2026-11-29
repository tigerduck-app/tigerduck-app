#if os(iOS)
import SwiftUI
import UIKit
import TigerDuckCore

struct MailNotificationSettingsView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var notificationsDenied = false
    @State private var editingRule: MailMuteRule?
    private let account: MailAccountManager

    /// Injectable purely so tests can drive a throwaway account instead of the app's real
    /// singleton (which reaches the real `UserDefaults`). Every caller in the app uses the
    /// default.
    /// Optional-defaulted-to-`nil` rather than `= .shared`: a default argument expression is
    /// type-checked in a nonisolated context, and `MailAccountManager.shared` is main-actor
    /// isolated, so spelling the singleton there is an isolation violation in the Swift 6
    /// language mode. Resolving it in this (main-actor) body keeps the seam identical.
    init(account: MailAccountManager? = nil) {
        self.account = account ?? .shared
    }

    /// Turning notifications on schedules a background refresh. After a rejected password
    /// `MailBackgroundRefresh.shouldRescheduleAfterHandling` refuses to reschedule, and the
    /// password is never retried (repeated failures lock the school account and its Wi-Fi), so
    /// the switch would offer something the app will not do. Signed out, there is nothing to
    /// check either.
    static func notificationsToggleIsEnabled(isLoggedIn: Bool, authFailed: Bool) -> Bool {
        isLoggedIn && !authFailed
    }

    @MainActor
    static func notificationsBinding(for account: MailAccountManager) -> Binding<Bool> {
        Binding(
            get: { account.notificationsEnabled },
            set: { account.setNotificationsEnabled($0, for: account.session.currentSignIn) }
        )
    }

    @MainActor
    static func muteBinding(for account: MailAccountManager) -> Binding<MailMuteSettings> {
        Binding(get: { account.muteSettings }, set: { account.setMuteSettings($0, for: account.session.currentSignIn) })
    }

    /// The pickers edit a time of day; a fixed January day keeps a daylight saving change out of it.
    static func pickerDate(minutes: Int, calendar: Calendar = TaipeiTime.calendar) -> Date {
        let day = calendar.startOfDay(for: Date(timeIntervalSinceReferenceDate: 0))
        return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) ?? day
    }

    static func minutes(of date: Date, calendar: Calendar = TaipeiTime.calendar) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    private static func timeBinding(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(get: { pickerDate(minutes: minutes.wrappedValue) }, set: { minutes.wrappedValue = Self.minutes(of: $0) })
    }

    private static func presetBinding(_ preset: MailMutePreset, in presets: Binding<Set<MailMutePreset>>) -> Binding<Bool> {
        Binding(
            get: { presets.wrappedValue.contains(preset) },
            set: { isOn in
                if isOn { presets.wrappedValue.insert(preset) } else { presets.wrappedValue.remove(preset) }
            }
        )
    }

    @MainActor
    static func save(_ rule: MailMuteRule, in account: MailAccountManager) {
        let mute = muteBinding(for: account)
        if let index = mute.wrappedValue.rules.firstIndex(where: { $0.id == rule.id }) {
            mute.wrappedValue.rules[index] = rule
        } else {
            mute.wrappedValue.rules.append(rule)
        }
    }

    var body: some View {
        let mute = Self.muteBinding(for: account)
        List {
            Section {
                Toggle(
                    String(localized: "school_mail_settings_notifications"),
                    isOn: Self.notificationsBinding(for: account)
                )
                .disabled(!Self.notificationsToggleIsEnabled(
                    isLoggedIn: account.isLoggedIn, authFailed: account.authFailed))
                if notificationsDenied {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    } label: {
                        Label(String(localized: "permission_not_granted_tap_settings"), systemImage: "gear")
                    }
                }
            } footer: {
                VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.xs) {
                    Text(String(localized: "school_mail_settings_notifications_hint"))
                    Text(String(localized: "school_mail_settings_background_refresh_hint"))
                }
            }

            Group {
                quietHoursSection(quietHours: mute.quietHours)
                let filters = String(localized: "school_mail_filters")
                Section(filters) {
                    ForEach(MailMutePreset.allCases, id: \.self) { preset in
                        Toggle(preset.title, isOn: Self.presetBinding(preset, in: mute.presets))
                            .settingsItem(preset.title, section: filters)
                    }
                }
                customRulesSection
            }
            .disabled(!account.notificationsEnabled)
        }
        .sheet(item: $editingRule) { rule in
            MailMuteRuleSheet(rule: rule, isNew: !account.muteSettings.rules.contains { $0.id == rule.id }) {
                Self.save($0, in: account)
            }
        }
        .navigationTitle(SettingsRow.mailNotifications.label)
        .task { notificationsDenied = await MailNotificationPermission.isDenied() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { notificationsDenied = await MailNotificationPermission.isDenied() }
        }
    }

    private func quietHoursSection(quietHours: Binding<MailQuietHours>) -> some View {
        let title = String(localized: "school_mail_quiet_hours")
        let start = String(localized: "school_mail_quiet_hours_start")
        let end = String(localized: "school_mail_quiet_hours_end")
        let days = String(localized: "school_mail_quiet_hours_days")
        return Section(title) {
            Toggle(title, isOn: quietHours.isEnabled)
                .settingsItem(title)
            if quietHours.wrappedValue.isEnabled {
                DatePicker(start, selection: Self.timeBinding(quietHours.startMinute), displayedComponents: .hourAndMinute)
                    .environment(\.timeZone, TaipeiTime.timeZone)
                    .settingsItem(start, section: title)
                DatePicker(end, selection: Self.timeBinding(quietHours.endMinute), displayedComponents: .hourAndMinute)
                    .environment(\.timeZone, TaipeiTime.timeZone)
                    .settingsItem(end, section: title)
                NavigationLink {
                    MailQuietDaysView(weekdays: quietHours.weekdays)
                } label: {
                    LabeledContent(days, value: MailQuietDaysView.summary(quietHours.wrappedValue.weekdays))
                }
                .settingsItem(days, section: title)
            }
        }
    }

    private var customRulesSection: some View {
        let custom = String(localized: "school_mail_filter_custom")
        let add = String(localized: "school_mail_filter_add")
        return Section(custom) {
            ForEach(account.muteSettings.rules) { rule in
                Button { editingRule = rule } label: { MailMuteRuleRow(rule: rule) }
            }
            .onDelete { Self.muteBinding(for: account).wrappedValue.rules.remove(atOffsets: $0) }
            Button(add) {
                editingRule = MailMuteRule(field: .from, op: .contains, value: "")
            }
            .settingsItem(add, section: custom)
        }
    }
}
#endif
