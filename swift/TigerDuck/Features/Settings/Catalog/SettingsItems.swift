import SwiftUI

// What the screens Settings opens hold beyond the catalog's rows, for search. An item listed here
// carries the same title and section on its screen (`settingsItem`), and SettingsSearchScreenTests
// fails for a listed item its screen does not show. Picker values, and a screen's main switch named
// as its row, are found as the row.

extension SettingsDestination {
    /// The screen's items in their order, as this state shows them.
    func items(in state: SettingsState) -> [SettingsItem] {
        switch self {
        case .page(let page): page.rows.flatMap(\.storageKinds).map { SettingsItem(title: $0.title) }
        case .notificationPermissions:
            [SettingsItem("permission_notifications_name"), SettingsItem("live_activity_settings_nav_title")]
        case .liveActivity: Self.liveActivityItems
        case .assignmentReminders: AssignmentReminderOffset.allCases.map { SettingsItem(title: $0.label) }
        case .classReminders: [SettingsItem("settings_class_reminder_lead_time")]
        case .mailNotifications: Self.mailNotificationItems(in: state)
        case .tigerSync: Self.tigerSyncItems
        case .syncContent: state.isCloudSyncOn ? Self.syncContentItems : []
        case .appIcon: AppIcon.choices.map { SettingsItem(AppIcon.titleKey(of: $0)) }
        case .apiEndpoint:
            [SettingsItem("settings_api_endpoint_effective_title"), SettingsItem("settings_api_endpoint_change_title")]
        case .storage:
            [SettingsItem("settings_storage_total")] + StorageKind.sections.flatMap { section in
                section.kinds.map { SettingsItem(title: $0.title, section: section.title) }
            }
        case .tabEditor:
            state.tabs.map { SettingsItem(title: $0.displayName) }
                + TabEditorView.addableFeatures(besides: state.tabs).map {
                    SettingsItem(title: $0.displayName, section: TabEditorView.addableTitle)
                }
                + [SettingsItem("tab_editor_reset_default")]
        case .courseNameSize:
            [SettingsItem("settings_font_size_preview_section"), SettingsItem("settings_font_size_picker_section"),
             SettingsItem("settings_font_size_reset_button")]
        }
    }

    private static var liveActivityItems: [SettingsItem] {
        let scenarios: LocalizedStringResource = "live_activity_settings_section_display_scenarios"
        let timing: LocalizedStringResource = "live_activity_settings_section_timing"
        return [
            SettingsItem("live_activity_settings_enable_toggle"),
            SettingsItem("live_activity_status_in_class", section: scenarios),
            SettingsItem("live_activity_status_class_preparing", section: scenarios),
            SettingsItem("live_activity_status_assignment_short", section: scenarios),
            SettingsItem("live_activity_settings_assignment_warning", section: timing),
            SettingsItem("live_activity_status_class_preparing", section: timing),
            SettingsItem("live_activity_settings_reset_defaults"),
        ]
    }

    private static func mailNotificationItems(in state: SettingsState) -> [SettingsItem] {
        let quietHours: LocalizedStringResource = "school_mail_quiet_hours"
        let quietTimes: [LocalizedStringResource] = state.isMailQuietHoursOn
            ? ["school_mail_quiet_hours_start", "school_mail_quiet_hours_end", "school_mail_quiet_hours_days"] : []
        let filters = String(localized: "school_mail_filters")
        return [SettingsItem(quietHours)] + quietTimes.map { SettingsItem($0, section: quietHours) }
            + MailMutePreset.allCases.map { SettingsItem(title: $0.title, section: filters) }
            + [SettingsItem("school_mail_filter_add", section: "school_mail_filter_custom")]
    }

    private static var tigerSyncItems: [SettingsItem] {
        let status: LocalizedStringResource = "sync_status_nav_label"
        return [
            SettingsItem("sync_essential_toggle"),
            SettingsItem("sync_courses_toggle"),
            SettingsItem("sync_content_nav_label", opens: .syncContent),
            SettingsItem("settings_server_push_label"),
            SettingsItem("sync_status_device_registered", section: status),
            SettingsItem("cloud_sync_device_id", section: status),
            SettingsItem("settings_learn_more_backend"),
            SettingsItem("onboarding_privacy_policy_label"),
            SettingsItem("onboarding_privacy_delete_account_label"),
        ]
    }

    private static var syncContentItems: [SettingsItem] {
        [
            SettingsItem("cloud_sync_assignments"),
            SettingsItem("sync_content_assignment_reminders"),
            SettingsItem("sync_content_live_activity"),
            SettingsItem("sync_content_class_table_all"),
            SettingsItem("cloud_sync_course_colours"),
            SettingsItem("cloud_sync_custom_course_names"),
        ]
    }
}

extension SettingsRow {
    /// What a page's storage row lists on its page.
    var storageKinds: [StorageKind] {
        switch self {
        case .mailStorage: [.mailAttachments, .mailCache, .mail]
        case .websiteData: [.browserDownloads, .websiteData]
        case .moodleStorage: [.moodleFiles, .moodleData]
        default: []
        }
    }
}
