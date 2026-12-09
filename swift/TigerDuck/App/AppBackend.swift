import Foundation

@MainActor
struct AppBackend {
    let authTokenManager: AuthTokenManager
    let pushCoordinator: PushCoordinator
    let identity: PushIdentity
    let cloudSyncCoordinator: CloudSyncCoordinator
    let cloudSyncPreference = CloudSyncPreference()
    let poller = RevisionPoller()
    let firstPullGate: FirstPullGate
    let localEdits: LocalEdits
    let edits: EditSender
    let uploads: SchoolDataUploader
    let holidays: HolidaySettingSender
    let relabeler = CourseRelabeler()

    init(authTokenManager: AuthTokenManager, pushCoordinator: PushCoordinator, identity: PushIdentity,
         cloudSync: CloudSyncCoordinator, account: AccountSession) {
        self.authTokenManager = authTokenManager
        BackendAuth.registerAccount(authTokenManager.backendAuth)
        self.pushCoordinator = pushCoordinator
        self.identity = identity
        cloudSyncCoordinator = cloudSync
        firstPullGate = FirstPullGate()
        localEdits = LocalEdits()
        edits = EditSender(
            coordinator: cloudSync, push: pushCoordinator, poller: poller, localEdits: localEdits, account: account
        )
        uploads = SchoolDataUploader(target: firstPullGate, backend: pushCoordinator)
        holidays = HolidaySettingSender(account: account, push: pushCoordinator, poller: poller)
    }
}

@MainActor
final class AppSyncParts {
    private unowned let app: AppEnvironment
    private(set) lazy var feed = ChangeFeedPull(app: app)
    private(set) lazy var fullSync = FullSyncRunner(app: app)
    private(set) lazy var conflicts = SyncConflicts(app: app)
    private(set) lazy var pushSchedule = PushScheduleSync(app: app)
    private(set) lazy var activation = SceneActivation(app: app)
    private(set) lazy var clubSubscriptions = ClubSubscriptionsSyncer(authTokenManager: app.authTokenManager)
    #if os(iOS)
    private(set) lazy var liveActivity = LiveActivityRefresher(app: app)
    private(set) lazy var notificationSettings = NotificationSettingsSyncer(
        authTokenManager: app.authTokenManager, preferences: liveActivity.preferences
    )
    #endif

    init(app: AppEnvironment) {
        self.app = app
    }
}
