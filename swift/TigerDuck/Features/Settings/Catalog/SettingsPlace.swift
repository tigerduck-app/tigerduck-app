import SwiftUI

nonisolated enum SettingsPlace: Hashable {
    case section(SettingsSection)
    case page(PageSettings)
}

nonisolated enum SettingsSection: CaseIterable {
    case account, appearance, notifications, pages, tigerSync, language, other, about

    var titleKey: LocalizedStringResource {
        switch self {
        case .account: "settings_section_account"
        case .appearance: "settings_section_appearance"
        case .notifications: "settings_section_notifications"
        case .pages: "settings_section_pages"
        case .tigerSync: "cloud_sync_title"
        case .language: "feature_category_language"
        case .other: "settings_section_other_settings"
        case .about: "settings_section_about"
        }
    }
}

nonisolated extension PageSettings {
    var section: SettingsSection {
        switch self {
        case .home, .classTable, .mail, .library: .pages
        case .browser, .moodle: .other
        case .accentGradient: .appearance
        case .aboutOthers: .about
        }
    }
}

nonisolated enum SettingsGate {
    case tigerSync, schoolSignIn, mailSignIn, librarySignIn

    var reasonKey: LocalizedStringResource {
        switch self {
        case .tigerSync: "settings_gate_tigersync"
        case .schoolSignIn: "settings_gate_school_sign_in"
        case .mailSignIn: "settings_gate_mail_sign_in"
        case .librarySignIn: "settings_gate_library_sign_in"
        }
    }

    func isOpen(in state: SettingsState) -> Bool {
        switch self {
        case .tigerSync: state.isCloudSyncOn || state.canTurnOnSync
        case .schoolSignIn: state.school.isSignedIn
        case .mailSignIn: state.mail.isSignedIn
        case .librarySignIn: state.library.isSignedIn
        }
    }
}

nonisolated extension SettingsRow {
    var place: SettingsPlace {
        switch self {
        case .schoolAccount, .libraryAccount, .mailAccount: .section(.account)
        case .accentColor, .visualPreset, .colorTheme, .tabBar: .section(.appearance)
        case .accentGradientOnWidgets, .accentGradientOnWatch, .accentGradientOnLiveActivities: .page(.accentGradient)
        case .notificationPermissions, .liveActivity, .assignmentReminders, .bulletinPush,
             .mailNotifications, .moodleNotifications, .inboxNotifications, .penPalNotifications: .section(.notifications)
        case .tigerSync: .section(.tigerSync)
        case .language: .section(.language)
        case .appIcon, .apiEndpoint, .storage: .section(.other)
        case .version, .checkForUpdates, .whatsNew, .website, .aboutOthers: .section(.about)
        case .serverStatus, .feedback, .privacyPolicy, .deleteAccount, .licenses, .sourceCode: .page(.aboutOthers)
        case .invertSlider, .showAssignmentScores: .page(.home)
        case .classTableList, .classTableExport, .pinTodayCourses, .markNow, .showClassroom, .outlineRequiredCourses, .showAllPeriods,
             .showWithdrawnCourses, .courseNameSize, .englishCourseNames, .englishClassroomNames, .mandarinClassroomNames,
             .reassignCourseColors: .page(.classTable)
        case .mailDisplayName, .mailStorage: .page(.mail)
        case .flipToLibrary: .page(.library)
        case .addressBar, .websiteData: .page(.browser)
        case .moodleOpenIn, .pinMyself, .guessDepartments, .moodleStorage: .page(.moodle)
        }
    }

    var gate: SettingsGate? {
        switch self {
        case .assignmentReminders, .liveActivity: .tigerSync
        case .bulletinPush, .moodleNotifications, .inboxNotifications, .penPalNotifications: .schoolSignIn
        case .mailNotifications, .mailDisplayName: .mailSignIn
        case .flipToLibrary: .librarySignIn
        default: nil
        }
    }

    var syncedFeature: SyncedFeature? {
        switch self {
        case .assignmentReminders: .assignmentReminders
        case .liveActivity: .liveActivity
        default: nil
        }
    }

    func isShown(in state: SettingsState) -> Bool {
        switch self {
        case .mailAccount, .mailNotifications, .mailDisplayName, .mailStorage: state.hasSchoolMail
        case .whatsNew: state.hasWhatsNew
        case .classTableList: state.hasImportedClassTables
        case .classTableExport: state.school.isSignedIn
        case .englishCourseNames, .englishClassroomNames: !state.isChineseUI
        case .mandarinClassroomNames: !state.isChineseUI && state.usesEnglishClassroomNames
        case .flipToLibrary: state.hasFlipToLibrary
        case .moodleOpenIn: state.hasMoodleApp
        case .accentGradientOnWatch: state.hasPairedWatch
        default: true
        }
    }

    func closedReason(in state: SettingsState) -> LocalizedStringResource? {
        guard let gate, !gate.isOpen(in: state) else { return nil }
        return gate.reasonKey
    }

    /// Whether the row opens or changes something right away, with no sync to turn on first.
    func isReady(in state: SettingsState) -> Bool {
        closedReason(in: state) == nil && syncedFeature?.missing(in: state).isEmpty != false
    }
}

nonisolated extension SyncedFeature {
    func missing(in state: SettingsState) -> [SyncSwitch] {
        missing(
            syncsTigerSync: state.isCloudSyncOn, choosesCourses: state.isCourseSyncOn, choosesAssignments: state.isAssignmentSyncOn
        )
    }
}
