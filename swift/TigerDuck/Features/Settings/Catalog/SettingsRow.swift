import SwiftUI

nonisolated enum SettingsRow: String, CaseIterable, Identifiable {
    case schoolAccount, libraryAccount, mailAccount
    case accentColor, accentGradientOnWidgets, accentGradientOnWatch, accentGradientOnLiveActivities
    case visualPreset, colorTheme, tabBar
    case notificationPermissions, liveActivity, assignmentReminders, bulletinPush
    case mailNotifications, moodleNotifications, inboxNotifications, penPalNotifications
    case invertSlider, showAssignmentScores
    case classTableList, classTableExport, pinTodayCourses, markNow, showClassroom, outlineRequiredCourses, showAllPeriods, showWithdrawnCourses
    case courseNameSize
    case englishCourseNames, englishClassroomNames, mandarinClassroomNames, reassignCourseColors
    case mailDisplayName, mailStorage
    case flipToLibrary
    case tigerSync
    case language
    case appIcon, apiEndpoint, storage
    case addressBar, websiteData
    case moodleOpenIn, pinMyself, guessDepartments, moodleStorage
    case version, checkForUpdates, whatsNew, website, aboutOthers
    case serverStatus, feedback, privacyPolicy, deleteAccount, licenses, sourceCode

    var id: Self { self }

    var label: String { String(localized: titleKey) }

    var titleKey: LocalizedStringResource {
        switch self {
        case .schoolAccount: "settings_account_ntust_system"
        case .libraryAccount: "settings_account_library_system"
        case .mailAccount: "school_mail_account_title"
        case .accentColor: "settings_accent_color"
        case .accentGradientOnWidgets: "settings_accent_gradient_on_widgets"
        case .accentGradientOnWatch: "settings_accent_gradient_on_watch"
        case .accentGradientOnLiveActivities: "settings_accent_gradient_on_live_activities"
        case .visualPreset: "settings_visual_preset_label"
        case .colorTheme: "settings_color_theme"
        case .tabBar: "tab_editor_title"
        case .tigerSync: "cloud_sync_title"
        case .notificationPermissions: "notification_permission_settings_nav_title"
        case .language: "settings_language"
        case .appIcon: "settings_app_icon"
        case .apiEndpoint: "settings_api_endpoint"
        case .storage, .mailStorage, .websiteData, .moodleStorage: "settings_storage_title"
        case .version: "settings_version"
        case .checkForUpdates: "settings_check_for_updates"
        case .serverStatus: "settings_check_server_status"
        case .feedback: "settings_feedback_bug_report"
        case .privacyPolicy: "settings_privacy_policy"
        case .deleteAccount: "settings_delete_account"
        case .licenses: "settings_open_source_licenses"
        case .sourceCode: "settings_view_source_code"
        case .whatsNew: "settings_whats_new"
        case .website: "settings_official_website"
        case .aboutOthers: "settings_about_others"
        case .invertSlider: "settings_invert_slider_direction"
        case .showAssignmentScores: "settings_show_assignment_scores"
        case .assignmentReminders: "settings_assignment_due_reminder"
        case .liveActivity: "live_activity_settings_nav_title"
        case .classTableList: "class_table_list_title"
        case .classTableExport: "class_table_export"
        case .pinTodayCourses: "settings_class_table_pin_today"
        case .markNow: "settings_class_table_mark_now"
        case .showClassroom: "settings_class_table_show_classroom"
        case .outlineRequiredCourses: "settings_class_table_outline_required"
        case .showAllPeriods: "settings_class_table_all_periods"
        case .showWithdrawnCourses: "settings_class_table_show_withdrawn"
        case .courseNameSize: "settings_font_size_title"
        case .englishCourseNames: "settings_use_english_course_abbreviation"
        case .englishClassroomNames: "settings_use_english_classroom_abbreviation"
        case .mandarinClassroomNames: "settings_classroom_mandarin_display"
        case .reassignCourseColors: "settings_reset_course_colors"
        case .bulletinPush: "bulletin_notifications_title"
        case .mailNotifications: "school_mail_settings_notifications"
        case .mailDisplayName: "school_mail_settings_display_name"
        case .flipToLibrary: "settings_library_flip_to_show_qr"
        case .addressBar: "browser_address_bar"
        case .moodleNotifications: "moodle_notification_settings_title"
        case .inboxNotifications: "inbox_notifications_title"
        case .penPalNotifications: "settings_pen_pal_notifications"
        case .moodleOpenIn: "settings_moodle_open_in"
        case .pinMyself: "course_members_pin_myself"
        case .guessDepartments: "course_members_show_guessed_departments"
        }
    }
}
