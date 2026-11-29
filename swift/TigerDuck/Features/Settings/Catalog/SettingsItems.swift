import SwiftUI

// An item listed here carries its title and section on its screen too (`settingsItem`). Picker values,
// and a screen's main switch named as its row, are found as the row.

extension SettingsDestination {
    func items(in state: SettingsState) -> [SettingsItem] {
        switch self {
        case .page(let page): page.rows.flatMap(\.storageKinds).map { SettingsItem(title: $0.title) }
        case .notificationPermissions:
            [SettingsItem(titleKey: "permission_notifications_name"), SettingsItem(titleKey: "live_activity_settings_nav_title")]
        case .liveActivity: Self.liveActivityItems
        case .assignmentReminders: AssignmentReminderOffset.allCases.map { SettingsItem(title: $0.label) }
        case .classReminders: [SettingsItem(titleKey: "settings_class_reminder_lead_time")]
        case .mailNotifications: Self.mailNotificationItems(in: state)
        case .tigerSync: Self.tigerSyncItems
        case .syncContent: Self.syncContentItems(in: state)
        case .appIcon: AppIcon.choices.map { SettingsItem(title: String(localized: AppIcon.titleKey(of: $0))) }
        case .apiEndpoint:
            [SettingsItem(titleKey: "settings_api_endpoint_effective_title"), SettingsItem(titleKey: "settings_api_endpoint_change_title")]
        case .storage:
            [SettingsItem(titleKey: "settings_storage_total")] + StorageKind.sections.flatMap { section in
                section.kinds.map { SettingsItem(title: $0.title, section: section.title) }
            }
        case .tabEditor:
            state.tabs.map { SettingsItem(title: $0.displayName) }
                + TabEditorView.addableFeatures(besides: state.tabs).map {
                    SettingsItem(title: $0.displayName, section: TabEditorView.addableTitle)
                }
                + [SettingsItem(titleKey: "tab_editor_reset_default")]
        case .courseNameSize:
            [SettingsItem(titleKey: "settings_font_size_preview_section"), SettingsItem(titleKey: "settings_font_size_picker_section"),
             SettingsItem(titleKey: "settings_font_size_reset_button")]
        }
    }

    private static var liveActivityItems: [SettingsItem] {
        let scenariosKey: LocalizedStringResource = "live_activity_settings_section_display_scenarios"
        let timingKey: LocalizedStringResource = "live_activity_settings_section_timing"
        return [
            SettingsItem(titleKey: "live_activity_settings_enable_toggle"),
            SettingsItem(titleKey: "live_activity_status_in_class", sectionKey: scenariosKey),
            SettingsItem(titleKey: "live_activity_status_class_preparing", sectionKey: scenariosKey),
            SettingsItem(titleKey: "live_activity_status_assignment_short", sectionKey: scenariosKey),
            SettingsItem(titleKey: "live_activity_settings_assignment_warning", sectionKey: timingKey),
            SettingsItem(titleKey: "live_activity_status_class_preparing", sectionKey: timingKey),
            SettingsItem(titleKey: "live_activity_settings_reset_defaults"),
        ]
    }

    private static func mailNotificationItems(in state: SettingsState) -> [SettingsItem] {
        let quietHoursKey: LocalizedStringResource = "school_mail_quiet_hours"
        let quietTimeKeys: [LocalizedStringResource] = [
            "school_mail_quiet_hours_start", "school_mail_quiet_hours_end", "school_mail_quiet_hours_days",
        ]
        let quietTimes = state.isMailQuietHoursOn ? quietTimeKeys : []
        let filters = String(localized: "school_mail_filters")
        return [SettingsItem(titleKey: quietHoursKey)] + quietTimes.map { SettingsItem(titleKey: $0, sectionKey: quietHoursKey) }
            + MailMutePreset.allCases.map { SettingsItem(title: $0.title, section: filters) }
            + [SettingsItem(titleKey: "school_mail_filter_add", sectionKey: "school_mail_filter_custom")]
    }

    private static var tigerSyncItems: [SettingsItem] {
        let statusKey: LocalizedStringResource = "sync_status_nav_label"
        return [
            SettingsItem(titleKey: "sync_essential_toggle"),
            SettingsItem(titleKey: "sync_courses_toggle"),
            SettingsItem(titleKey: "sync_content_nav_label", opens: .syncContent),
            SettingsItem(titleKey: "settings_server_push_label"),
            SettingsItem(titleKey: "sync_status_device_registered", sectionKey: statusKey),
            SettingsItem(titleKey: "cloud_sync_device_id", sectionKey: statusKey),
            SettingsItem(titleKey: "settings_learn_more_backend"),
            SettingsItem(titleKey: "onboarding_privacy_policy_label"),
            SettingsItem(titleKey: "onboarding_privacy_delete_account_label"),
        ]
    }

    private static func syncContentItems(in state: SettingsState) -> [SettingsItem] {
        let dimmedWhileOff = [
            SettingsItem(titleKey: "sync_content_assignment_reminders"), SettingsItem(titleKey: "sync_content_live_activity"),
        ]
        guard state.isCloudSyncOn else { return dimmedWhileOff }
        return [SettingsItem(titleKey: "cloud_sync_assignments")] + dimmedWhileOff + [
            SettingsItem(titleKey: "sync_content_class_table_all"), SettingsItem(titleKey: "cloud_sync_course_colours"),
            SettingsItem(titleKey: "cloud_sync_custom_course_names"),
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
