import Defaults
import Foundation
import TigerDuckCore

extension BrowserAddressBar: Defaults.Serializable, Defaults.PreferRawRepresentable {}
extension BrowserDataState: Defaults.Serializable, Defaults.PreferRawRepresentable {}
extension BrowserAppearance: Defaults.Serializable, Defaults.PreferRawRepresentable {}
extension MoodleOpenTarget: Defaults.Serializable, Defaults.PreferRawRepresentable {}
extension VisualPreset: Defaults.Serializable, Defaults.PreferRawRepresentable {}
extension AppAppearance: Defaults.Serializable, Defaults.PreferRawRepresentable {}
extension AppIcon: Defaults.Serializable, Defaults.PreferRawRepresentable {}
extension AccentGradient: Defaults.Serializable {}
extension EditTime: Defaults.Serializable {}
extension AppHomeCopy: Defaults.Serializable {}
extension CrashReport: Defaults.Serializable {}
extension CourseEvaluationRulesStore.Copy: Defaults.Serializable {}

nonisolated extension Defaults.Keys {
    static let hasCompletedOnboarding = Key<Bool>(
        AppConstants.UserDefaultsKeys.hasCompletedOnboarding,
        default: false
    )
    static let appHasBeenInstalled = Key<Bool>(
        AppConstants.UserDefaultsKeys.appHasBeenInstalled,
        default: false
    )
    static let accentColorHex = Key<Int>(
        AppConstants.UserDefaultsKeys.accentColorHex,
        default: 0x007AFF
    )
    /// Its first stop is also saved as `accentColorHex`, which builds without gradients read.
    static let accentGradient = Key<AccentGradient?>(
        AppConstants.UserDefaultsKeys.accentGradient,
        default: nil
    )
    static let accentGradientOnWidgets = Key<Bool>(AppConstants.UserDefaultsKeys.accentGradientOnWidgets, default: false)
    static let accentGradientOnWatch = Key<Bool>(AppConstants.UserDefaultsKeys.accentGradientOnWatch, default: false)
    static let accentGradientOnLiveActivities = Key<Bool>(
        AppConstants.UserDefaultsKeys.accentGradientOnLiveActivities,
        default: false
    )
    static let browserAddressBar = Key<BrowserAddressBar>(
        AppConstants.UserDefaultsKeys.browserAddressBar,
        default: .top
    )
    static let browserDataState = Key<BrowserDataState>(
        AppConstants.UserDefaultsKeys.browserDataState,
        default: .empty
    )
    static let browserAppearance = Key<BrowserAppearance>(
        AppConstants.UserDefaultsKeys.browserAppearance,
        default: .automatic
    )
    static let mailTextZoom = Key<Int>(AppConstants.UserDefaultsKeys.mailTextZoom, default: PageZoom.standard)
    static let textFileWrapsLines = Key<Bool>(AppConstants.UserDefaultsKeys.textFileWrapsLines, default: true)
    static let textFileShowsLineNumbers = Key<Bool>(AppConstants.UserDefaultsKeys.textFileShowsLineNumbers, default: true)
    static let textFileDarkTheme = Key<Bool>(AppConstants.UserDefaultsKeys.textFileDarkTheme, default: true)
    static let textFileShowsWhitespace = Key<Bool>(AppConstants.UserDefaultsKeys.textFileShowsWhitespace, default: false)
    static let textFileFontSize = Key<Int?>(AppConstants.UserDefaultsKeys.textFileFontSize)
    static let moodleOpenTarget = Key<MoodleOpenTarget>(
        AppConstants.UserDefaultsKeys.moodleOpenTarget,
        default: .platformDefault
    )
    static let pinMyselfInCourseMembers = Key<Bool>(
        AppConstants.UserDefaultsKeys.pinMyselfInCourseMembers,
        default: true
    )
    static let guessDepartmentsInCourseMembers = Key<Bool>(
        AppConstants.UserDefaultsKeys.guessDepartmentsInCourseMembers,
        default: false
    )
    static let inboxNotifications = Key<Bool>(AppConstants.UserDefaultsKeys.inboxNotifications, default: true)
    static let configuredTabsData = Key<Data?>(
        AppConstants.UserDefaultsKeys.configuredTabs
    )
    static let macConfiguredTabsData = Key<Data?>(
        AppConstants.UserDefaultsKeys.macConfiguredTabs
    )
    static let invertSliderDirection = Key<Bool>(
        AppConstants.UserDefaultsKeys.invertSliderDirection,
        default: false
    )
    static let showsAssignmentScores = Key<Bool>(AppConstants.UserDefaultsKeys.showsAssignmentScores, default: false)
    static let marksNowOnClassTable = Key<Bool>(AppConstants.UserDefaultsKeys.marksNowOnClassTable, default: true)
    static let flipToLibraryEnabled = Key<Bool>(
        AppConstants.UserDefaultsKeys.flipToLibraryEnabled,
        default: false
    )
    static let visualPreset = Key<VisualPreset>(
        AppConstants.UserDefaultsKeys.visualPreset,
        default: .default
    )
    static let appAppearance = Key<AppAppearance>("appAppearance", default: .system)
    /// Per device and never synced: `nil` shows the Default icon, `defaultAppIcon`.
    static let appIcon = Key<AppIcon?>("appIcon")
    /// The icon the Default choice shows, the first of the portal's order this build ships.
    static let defaultAppIcon = Key<AppIcon?>("defaultAppIcon")
    static let appHome = Key<AppHomeCopy?>("appHome")
    static let emptyClassroomBuildingOrder = Key<[String]>("emptyClassroomBuildingOrder", default: [])
    static let courseEvaluationRules = Key<CourseEvaluationRulesStore.Copy?>("courseEvaluationRules")
    /// SHA-256 of each evaluation page `CourseEvaluationReports` sent, the latest 200.
    static let courseEvaluationReportedPages = Key<[String]>("courseEvaluationReportedPages", default: [])
    static let moodleReportCheckedAt = Key<Date?>("moodleReportCheckedAt")
    static let assignmentReminderOffsetsData = Key<Data?>(
        AppConstants.UserDefaultsKeys.assignmentReminderOffsets
    )
    static let isAssignmentReminderEnabled = Key<Bool>(
        AppConstants.UserDefaultsKeys.isAssignmentReminderEnabled,
        default: true
    )
    static let isLiveActivityEnabled = Key<Bool>(
        AppConstants.UserDefaultsKeys.isLiveActivityEnabled,
        default: true
    )
    #if os(iOS)
    // iOS-only: the default values come from LiveActivityPreferencesStore, which depends
    // on ActivityKit, and ActivityKit has no macOS equivalent. Every reader of these keys
    // is iOS-only too.
    static let assignmentLiveActivityLeadTime = Key<Double>(
        AppConstants.UserDefaultsKeys.assignmentLiveActivityLeadTime,
        default: LiveActivityPreferencesStore.defaultAssignmentLeadTime
    )
    static let classPreparingLeadTime = Key<Double>(
        AppConstants.UserDefaultsKeys.classPreparingLeadTime,
        default: LiveActivityPreferencesStore.defaultClassPreparingLeadTime
    )
    #endif
    static let showAssignmentScenario = Key<Bool>(
        AppConstants.UserDefaultsKeys.showAssignmentScenario,
        default: true
    )
    static let showClassPreparingScenario = Key<Bool>(
        AppConstants.UserDefaultsKeys.showClassPreparingScenario,
        default: true
    )
    static let showInClassScenario = Key<Bool>(
        AppConstants.UserDefaultsKeys.showInClassScenario,
        default: true
    )
    static let homeAssignmentFilter = Key<String>(
        AppConstants.UserDefaultsKeys.homeAssignmentFilter,
        default: AssignmentFilter.incomplete.rawValue
    )

    static let syncCourses = Key<Bool>("syncCourses", default: true)
    static let syncAssignments = Key<Bool>("syncAssignments", default: true)
    static let syncPreferencesPushPending = Key<Bool>("syncPreferencesPushPending", default: false)

    static let academicCalendarCache = Key<Data>("academicCalendarCache", default: Data())
    static let academicCalendarETag = Key<String>("academicCalendarETag", default: "")

    static let pushServerEnabled = Key<Bool>(
        AppConstants.UserDefaultsKeys.pushServerEnabled,
        default: true
    )
    static let bulletinPushEnabled = Key<Bool>(
        AppConstants.UserDefaultsKeys.bulletinPushEnabled,
        default: true
    )
    static let penPalPushEnabled = Key<Bool>("penPalPushEnabled", default: true)
    static let pushServerURLOverride = Key<String?>(
        AppConstants.UserDefaultsKeys.pushServerURLOverride
    )
    static let serverPushUserOptOut = Key<Bool>(
        AppConstants.UserDefaultsKeys.serverPushUserOptOut,
        default: false
    )
    static let pushDeviceSecretRefused = Key<Bool>("pushDeviceSecretRefused", default: false)
    static let versionReportedBuild = Key<String?>("versionReportedBuild")
    static let notificationPermissionReported = Key<String?>("notificationPermissionReported")
    static let pendingCrashReports = Key<[CrashReport]>("pendingCrashReports", default: [])
    static let crashLaunchAccounts = Key<[LaunchAccounts.Launch]>("crashLaunchAccounts", default: [])
    static let shownServerPopupIds = Key<[String]>(
        AppConstants.UserDefaultsKeys.shownServerPopupIds,
        default: []
    )

    static let bulletinReadIds = Key<Set<Int>>(
        AppConstants.UserDefaultsKeys.bulletinReadIds,
        default: []
    )

    static let appLanguage = Key<String>(
        AppConstants.UserDefaultsKeys.appLanguage,
        default: "system"
    )
    static let useEnglishCourseAbbreviation = Key<Bool>(
        AppConstants.UserDefaultsKeys.useEnglishCourseAbbreviation,
        default: true
    )
    static let useEnglishClassroomAbbreviation = Key<Bool>(
        AppConstants.UserDefaultsKeys.useEnglishClassroomAbbreviation,
        default: true
    )
    static let classroomMandarinDisplay = Key<String>(
        AppConstants.UserDefaultsKeys.classroomMandarinDisplay,
        default: "original"
    )

    static let skippedUpdateVersion = Key<String?>(
        AppConstants.UserDefaultsKeys.skippedUpdateVersion
    )
    static let lastUpdateCheckAt = Key<Date?>(
        AppConstants.UserDefaultsKeys.lastUpdateCheckAt
    )
    static let internalTestFlightBuild = Key<String?>(AppConstants.UserDefaultsKeys.internalTestFlightBuild)
    static let lastReportedUnparseableStoreVersion = Key<String?>(
        AppConstants.UserDefaultsKeys.lastReportedUnparseableStoreVersion
    )
    static let lastPromptedUpdateVersion = Key<String?>(
        AppConstants.UserDefaultsKeys.lastPromptedUpdateVersion
    )
    static let lastPromptedUpdateAt = Key<Date?>(
        AppConstants.UserDefaultsKeys.lastPromptedUpdateAt
    )
    static let lastShownWhatsNewVersion = Key<String?>(
        AppConstants.UserDefaultsKeys.lastShownWhatsNewVersion
    )
}

nonisolated extension AccountKeys {
    static let assignmentMarksSyncedOnce = AccountKey<Bool>("assignmentMarksSyncedOnce", default: false)
    static let browserDesktopSites = AccountKey<[String]>(AppConstants.UserDefaultsKeys.browserDesktopSites, default: [])
    /// Each site's page zoom in percent, by host; a site at 100% has no entry.
    static let browserZoom = AccountKey<[String: Int]>(AppConstants.UserDefaultsKeys.browserZoom, default: [:])
    static let bulletinsSyncedAt = AccountKey<Date?>("bulletinsSyncedAt")
    static let categoriesSyncedOnce = AccountKey<Set<SyncCategory>>("categoriesSyncedOnce", default: [])
    static let classTableSelectedSemester = AccountKey<String?>(
        AppConstants.UserDefaultsKeys.classTableSelectedSemester
    )
    /// The account's `club_subscriptions` document as this device holds it (`ClubSubscriptionsDocument`).
    static let clubSubscriptions = AccountKey<Data?>("clubSubscriptions")
    /// The course changes of the courses in `courseChangesList`, as the backend answered them.
    static let courseChanges = AccountKey<Data>("courseChanges", default: Data())
    /// `CourseChangeList.key` of the request `courseChanges` answers.
    static let courseChangesList = AccountKey<String>("courseChangesList", default: "")
    static let courseChangesVersion = AccountKey<String>("courseChangesVersion", default: "")
    static let clubSubscriptionsPushPending = AccountKey<Bool>("clubSubscriptionsPushPending", default: false)
    static let cloudSyncEnabled = AccountKey<Bool>(
        AppConstants.UserDefaultsKeys.cloudSyncEnabled,
        default: true
    )
    static let courseRowIdsSeen = AccountKey<[String: Int]>("courseRowIdsSeen", default: [:])
    /// The Keychain item that holds the school account does not read back behind the lock screen,
    /// and UserDefaults does.
    static let demoSignedIn = AccountKey<Bool>("demoSignedIn", default: false)
    static let emptyClassroomBuilding = AccountKey<String?>("emptyClassroomBuilding")
    static let holidayNotifyOverrides = AccountKey<[Int]>("holidayNotifyOverrides", default: [])
    /// When each holiday's setting last changed here, keyed by holiday id; its upload sends it.
    static let holidayOverrideEditClocks = AccountKey<[String: EditTime]>("holidayOverrideEditClocks", default: [:])
    static let holidayOverrideEditFloors = AccountKey<[String: EditTime]>("holidayOverrideEditFloors", default: [:])
    static let holidayOverridesAwaitingUpload = AccountKey<[Int]>(
        "holidayOverridesAwaitingUpload", default: []
    )
    static let lastSeenCoursesResetAt = AccountKey<Date?>("lastSeenCoursesResetAt")
    static let libraryStoredPasswordRefusals = AccountKey<Int>("libraryStoredPasswordRefusals", default: 0)
    static let libraryStoredPasswordRefusedAt = AccountKey<Date?>("libraryStoredPasswordRefusedAt")
    static let manualGrades = AccountKey<[String: String]>("manualGrades", default: [:])
    static let notificationSettingsPushPending = AccountKey<Bool>(
        AppConstants.UserDefaultsKeys.notificationSettingsPushPending,
        default: false
    )
    static let notificationSettingsPushSendsEveryField = AccountKey<Bool>("notificationSettingsPushSendsEveryField", default: false)
    /// The notification settings as this device last synced them; a push sends only the fields
    /// that differ. See docs/decisions/0002-notification-settings-json-merge.md.
    static let notificationSettingsSyncedPreferences = AccountKey<Data?>("notificationSettingsSyncedPreferences")
    /// The Keychain returns nil when the item is absent and when it cannot be read right now;
    /// `SecureStore` cannot tell which, since Valet throws for both and `try?` flattens it.
    /// So nil is not evidence of being signed out; treating it so sends a signed-in user to
    /// the login prompt. UserDefaults stays readable when the Keychain is not, and the secret
    /// itself lives only in the Keychain. Raised by login and any successful credential
    /// read; lowered only by logout, the one time a nil read is authoritative.
    static let ntustCredentialsPresent = AccountKey<Bool>(
        "ntustCredentialsPresent",
        default: false
    )
    static let ntustStoredPasswordRefusals = AccountKey<Int>("ntustStoredPasswordRefusals", default: 0)
    static let ntustStoredPasswordRefusedAt = AccountKey<Date?>("ntustStoredPasswordRefusedAt")
    static let ntustStoredPasswordUnansweredAt = AccountKey<Date?>("ntustStoredPasswordUnansweredAt")
    static let ntustStoredPasswordWrong = AccountKey<Bool>("ntustStoredPasswordWrong", default: false)
    /// The account's `home_layout` document as this device holds it (`HomeLayoutDocument`).
    static let homeLayoutDocument = AccountKey<Data?>("homeLayoutDocument")
    static let homeLayoutPushPending = AccountKey<Bool>("homeLayoutPushPending", default: false)
    /// The account's `pen_pals` document as this device holds it (`PenPalsDocument`).
    static let penPalsDocument = AccountKey<Data?>("penPalsDocument")
    static let penPalsDocumentPushPending = AccountKey<Bool>("penPalsDocumentPushPending", default: false)
    /// The student's own pairing link as last read (`PenPalAPI.OwnLink`), shown while offline.
    static let penPalLink = AccountKey<Data?>("penPalLink")
    /// The ids of the pen pal requests the backend last said wait for an answer.
    static let penPalRequestsWaiting = AccountKey<[String]>("penPalRequestsWaiting", default: [])
    static let penPalsPageDocument = AccountKey<Data?>("penPalsPageDocument")
    static let penPalsPagePushPending = AccountKey<Bool>("penPalsPagePushPending", default: false)
    /// The account's `schedule_display` document as this device holds it (`ScheduleDisplayDocument`).
    static let scheduleDisplayDocument = AccountKey<Data?>("scheduleDisplayDocument")
    static let scheduleDisplayPushPending = AccountKey<Bool>("scheduleDisplayPushPending", default: false)
    static let pendingConflictCategories = AccountKey<Set<SyncCategory>>("pendingConflictCategories", default: [])
    static let schoolDataSyncedAt = AccountKey<Date?>("schoolDataSyncedAt")
    static let schoolDepartment = AccountKey<SchoolDepartment?>("schoolDepartment")
    static let semesterResetAt = AccountKey<[String: Date]>("semesterResetAt", default: [:])
    static let semesterResetClocks = AccountKey<[String: Int64]>("semesterResetClocks", default: [:])
    static let ssoLoginTimestamp = AccountKey<Double?>(AppConstants.UserDefaultsKeys.ssoLoginTimestamp)
    /// Course evaluations posted with no known outcome (`CourseEvaluationUnsure`).
    static let courseEvaluationUnsureCourses = AccountKey<Set<String>>("courseEvaluationUnsureCourses", default: [])
    static let courseEvaluationCheck = AccountKey<CourseEvaluationCheck?>("courseEvaluationCheck")
    static let courseEvaluationCheckAttemptedAt = AccountKey<Date?>("courseEvaluationCheckAttemptedAt")
}
