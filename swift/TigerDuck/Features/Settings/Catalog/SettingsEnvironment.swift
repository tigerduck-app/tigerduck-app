import Defaults
import SwiftUI

extension View {
    func settingsEnvironment() -> some View {
        modifier(SettingsEnvironment())
    }
}

extension SettingsState {
    init(app: AppEnvironment, isCloudSyncOn: Bool, isCourseSyncOn: Bool, isAssignmentSyncOn: Bool) {
        self.init(
            school: app.authService, library: app.library, mail: .shared, watch: app.watchSync, isCloudSyncOn: isCloudSyncOn
        )
        self.isCourseSyncOn = isCourseSyncOn
        self.isAssignmentSyncOn = isAssignmentSyncOn
        canTurnOnSync = school.isSignedIn && !app.authService.session.currentSignIn.isDemo
        isChineseUI = !LanguageManager.isCurrentLanguageNonChinese(appLanguage: app.preferences.appLanguage)
        usesEnglishClassroomNames = app.preferences.useEnglishClassroomAbbreviation
        hasFlipToLibrary = LibrarySettingsView.isAvailable
        hasSchoolMail = SchoolMailAvailability.isEnabled
        hasWhatsNew = app.updateNotifyCoordinator.hasWhatsNewContent(in: app)
        hasMoodleApp = LinkRouting.isMoodleAppInstalled
        isCheckingForUpdate = app.updateNotifyCoordinator.isCheckingForUpdate
        hasImportedClassTables = ImportedClassTableStore.shared.hasImportedClassTables
        tabs = app.preferences.configuredTabs
    }

    init(
        school: AuthService, library: LibraryAccountStatus, mail: MailAccountManager, watch: WatchSyncCoordinator,
        isCloudSyncOn: Bool
    ) {
        self.init(
            school: Account(isSignedIn: school.hasStoredCredentials, name: school.storedStudentId),
            library: Account(isSignedIn: library.isLoggedIn, name: library.username),
            mail: Self.mailAccount(mail),
            mailSignInFailed: mail.authFailed,
            isCloudSyncOn: isCloudSyncOn,
            hasPairedWatch: watch.hasPairedWatch
        )
        isMailQuietHoursOn = mail.muteSettings.quietHours.isEnabled
    }

    static func mailAccount(_ mail: MailAccountManager) -> Account {
        Account(isSignedIn: mail.isLoggedIn, name: mail.studentID)
    }
}

private struct SettingsEnvironment: ViewModifier {
    @Environment(AppEnvironment.self) private var app: AppEnvironment?
    /// Observed: a bare `Defaults[...]` read is one SwiftUI never subscribes to.
    @AccountDefault(.cloudSyncEnabled) private var cloudSyncEnabled
    @Default(.syncCourses) private var syncCourses
    @Default(.syncAssignments) private var syncAssignments

    func body(content: Content) -> some View {
        if let app {
            content
                .environment(\.settingsState, SettingsState(
                    app: app, isCloudSyncOn: cloudSyncEnabled, isCourseSyncOn: syncCourses,
                    isAssignmentSyncOn: syncAssignments
                ))
                .environment(app.preferences)
        } else {
            content
        }
    }
}
