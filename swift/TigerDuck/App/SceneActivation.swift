import Defaults
import Foundation

@MainActor
final class SceneActivation {
    private unowned let app: AppEnvironment
    private(set) var refreshTask: Task<Void, Never>?
    private var returnTask: Task<Void, Never>?
    private var launchRefresh = LaunchRefresh()
    private var loadsBehindOnboarding = false
    private var courseChangeList: StoreObservation?
    private lazy var offlineRetry = OfflineRetry { [weak self] in self?.refresh() }

    init(app: AppEnvironment) {
        self.app = app
    }

    func sceneAppeared() {
        followCourseChangeList()
        refresh()
        if refreshTask != nil { launchRefresh.started() }
        startCloudSyncIfEnabled()
        #if os(iOS)
        Task { await LibraryService.signInIfCredentialed() }
        ArchiveCache.shared.sweep()
        #endif
        app.updateNotifyCoordinator.checkInBackground()
    }

    private func followCourseChangeList() {
        guard courseChangeList == nil else { return }
        courseChangeList = StoreObservation(
            read: {
                _ = (CourseStore.shared.revision, ImportedClassTableStore.shared.revision, AcademicCalendarStore.shared.calendar)
            },
            onChange: { [app] in
                let signIn = app.authService.session.currentSignIn
                Task { await CourseChangeStore.shared.listChanged(for: signIn) }
            }
        )
    }

    func backendSignedIn() {
        Task { [app] in await app.documents.sync() }
        let signIn = app.authService.session.currentSignIn
        Task { await SchoolRefresh.courseChanges(for: signIn) }
        SchoolRefresh.penPals(for: signIn)
    }

    func becameActive() {
        offlineRetry.isInFront = true
        Task { await CrashReportUploads.send() }
        #if os(iOS)
        Task { await AppIconSwitch.reconcile() }
        #endif
        returnTask?.cancel()
        guard !app.authService.session.currentSignIn.isDemo else {
            #if os(iOS)
            returnTask = Task { [app] in await app.liveActivity.refresh() }
            #endif
            return
        }
        let refreshesFully = app.hasCompletedOnboarding && offlineRetry.isDue
        let isCovered = launchRefresh.coversActivation() && !refreshesFully
        if !refreshesFully, !isCovered {
            SchoolRefresh.backendFeeds(for: app.authService.session.currentSignIn)
            refreshAppHome()
        }
        returnTask = Task { [app] in
            #if os(iOS)
            await app.liveActivity.refresh()
            guard !Task.isCancelled else { return }
            #endif
            app.pushSchedule.requestSync()
            await app.authService.session.withSignIn { await app.pushSchedule.refreshMoodleCredentials(for: $0) }
        }
        if refreshesFully { refresh() } else if !isCovered { refreshOnReturn() }
        #if os(iOS)
        Task { await LibraryService.signInIfCredentialed() }
        #endif
        app.pushCoordinator.returnedToApp()
        app.updateNotifyCoordinator.checkInBackground()
    }

    func enteredBackground() {
        offlineRetry.isInFront = false
        launchRefresh = LaunchRefresh()
        app.feed.stopPolling()
        CacheList.shared.stop()
        #if os(iOS)
        InboxStore.shared.keepChoices(for: app.authService.session.currentSignIn)
        BackgroundRefresh.update()
        #endif
    }

    #if os(iOS)
    func checkInboxInBackground() async {
        await InboxRefresh.runInBackground(auth: app.authService, for: app.authService.session.currentSignIn)
    }
    #endif

    func startCloudSyncIfEnabled() {
        if app.cloudSyncCoordinator.state == .active {
            app.cloudSyncCoordinator.start()
        }
    }

    private func refreshAppHome() {
        guard app.hasCompletedOnboarding, !app.authService.session.currentSignIn.isDemo else { return }
        Task {
            await AppHomeFetch.refresh()
            #if os(iOS)
            if let order = Defaults[.appHome]?.answer.iconOrder { await AppIconSwitch.follow(order: order) }
            #endif
        }
    }

    func signedInDuringOnboarding() {
        loadsBehindOnboarding = true
        refresh()
    }

    func onboardingCompleted() {
        guard loadsBehindOnboarding, let refreshTask else { return refresh() }
        loadsBehindOnboarding = false
        refreshAppHome()
        let signIn = app.authService.session.currentSignIn
        Task { await SchoolRefresh.courseChanges(for: signIn) }
        Task { [app] in
            await refreshTask.value
            guard !offlineRetry.isDue else { return refresh() }
            #if os(iOS)
            CourseEvaluationReminder.check(auth: app.authService, for: signIn, manual: false)
            #endif
        }
    }

    func refresh(recheckSubmissions: Bool = false) {
        guard app.hasCompletedOnboarding || loadsBehindOnboarding, !app.authService.session.currentSignIn.isDemo else { return }
        app.feed.startPolling(pollNow: false)
        SchoolRefresh.backendFeeds(for: app.authService.session.currentSignIn)
        refreshAppHome()
        refreshTask?.cancel()
        TransientRetry.hurry()
        let signIn = app.authService.session.currentSignIn
        refreshTask = Task { [app] in
            // Behind a captive Wi-Fi login page the link is "satisfied" but egress is blocked, and
            // the pinned NTUST hosts would fail with an ATS error; say "no internet" instead.
            guard await SchoolRefresh.begin(for: signIn) else { return }
            do {
                InboxStore.shared.holdNews()
                defer { InboxStore.shared.releaseNews() }
                if recheckSubmissions { MoodleEnrolledCoursesService.dropSharedAnswer() }
                await RefreshOrder.run(
                    pull: { await app.fullSync.sync(followUpIfBusy: true) },
                    pushOutbox: { await app.cloudSyncCoordinator.syncTick() },
                    fetchSchool: {
                        await Self.fetchSchoolData(app.authService, recheckSubmissions, afterBackendPull: $0, for: signIn)
                    }
                )
                guard !Task.isCancelled else { return }
                NTUSTSessionManager.shared.loadingState = .loaded
                #if os(iOS)
                CourseEvaluationReminder.check(auth: app.authService, for: signIn, manual: false)
                InboxRefresh.start(auth: app.authService, for: signIn)
                #endif
            }
            app.uploads.reportMoodleNotifications(for: signIn)
            await self.refreshDepartment(for: signIn)
            await self.loadCacheList(for: signIn)
        }
    }

    private func refreshDepartment(for signIn: SignIn) async {
        await SchoolRefresh.department(of: app.authService.storedStudentId, for: signIn) { [auth = app.authService] in
            guard await auth.ensureAuthenticated(for: signIn) else { throw CourseServiceError.notAuthenticated }
            return try await StudentDepartmentService.fetch(
                studentId: $0, session: NTUSTSessionManager.shared.session, for: signIn
            )
        }
        app.uploads.uploadDepartment(for: signIn)
    }

    func cancelRefresh() {
        loadsBehindOnboarding = false
        refreshTask?.cancel()
        refreshTask = nil
    }

    private func refreshOnReturn() {
        guard app.hasCompletedOnboarding else {
            app.feed.startPolling()
            return
        }
        let signIn = app.authService.session.currentSignIn
        Task { [app] in
            InboxStore.shared.holdNews()
            defer { InboxStore.shared.releaseNews() }
            await RefreshOrder.run(
                pull: { await app.feed.pollOnReturn() },
                pushOutbox: { await app.cloudSyncCoordinator.syncTick() },
                fetchSchool: {
                    await AssignmentFetch.refreshAssignmentsIfDue(authService: app.authService, afterBackendPull: $0, for: signIn)
                }
            )
            #if os(iOS)
            CourseEvaluationReminder.check(auth: app.authService, for: signIn, manual: false)
            InboxRefresh.start(auth: app.authService, for: signIn)
            #endif
            app.uploads.uploadDepartment(for: signIn)
            app.uploads.reportMoodleNotifications(for: signIn)
            await loadCacheList(for: signIn)
        }
    }

    /// Not without a backend session: asking for the rollout would sign in for one.
    private func loadCacheList(for signIn: SignIn) async {
        #if os(iOS)
        await InboxRefresh.started?.value
        #endif
        guard await app.authTokenManager.isLoggedIn, await MoodleTokenService.shared.currentToken(for: signIn) != nil,
              offlineRetry.isInFront, signIn.isCurrent, let context = MoodleCacheContext.signedIn(app.authService, for: signIn) else { return }
        CacheList.shared.start(CacheListEntry.moodle(in: context), in: context)
    }

    private static func fetchSchoolData(
        _ authService: AuthService, _ recheckSubmissions: Bool, afterBackendPull: @escaping PullGate, for signIn: SignIn
    ) async {
        async let assignments = AssignmentFetch.fetchAssignments(
            authService: authService, recheckSubmissions: recheckSubmissions, afterBackendPull: afterBackendPull, for: signIn
        )
        async let schoolEvents = SchoolRefresh.schoolEvents(authService: authService, for: signIn)
        async let courses: Void = fetchCurrentTerm(authService, afterBackendPull: afterBackendPull, for: signIn)
        let (_, fetchedSchoolEvents, _) = await (assignments, schoolEvents, courses)
        guard !Task.isCancelled, let fetchedSchoolEvents else { return }
        var calendarCache = AssignmentStore.shared.loadCalendarEvents()
        calendarCache.removeAll { $0.source == .school }
        calendarCache.append(contentsOf: fetchedSchoolEvents)
        AssignmentStore.shared.saveCalendarEvents(calendarCache, for: signIn)
    }

    private static func fetchCurrentTerm(
        _ authService: AuthService, afterBackendPull: @escaping PullGate, for signIn: SignIn
    ) async {
        guard let studentId = authService.storedStudentId else { return }
        let semester = CourseSelectionService.currentSemesterCode()
        if CourseSelectionService.needsSchoolSession(studentId: studentId, semester: semester) {
            guard await authService.ensureAuthenticated(for: signIn) else { return }
        } else {
            Task { await authService.ensureBackendSignedIn() }
        }
        _ = await CourseFetch.fetchCourses(authService: authService, semester: semester, afterBackendPull: afterBackendPull, for: signIn)
    }
}

/// A launch both shows the scene and activates it, so the refresh the first starts covers the
/// second. A scene shown in the background is activated later and refreshes then.
struct LaunchRefresh {
    private var startedAt: ContinuousClock.Instant?

    mutating func started(at now: ContinuousClock.Instant = .now) { startedAt = now }

    mutating func coversActivation(at now: ContinuousClock.Instant = .now) -> Bool {
        defer { startedAt = nil }
        return startedAt.map { now - $0 < .seconds(5) } ?? false
    }
}

enum RefreshOrder {
    static func run(
        pull: @escaping @MainActor () async -> Void,
        pushOutbox: @escaping @MainActor () async -> Void,
        fetchSchool: @MainActor (_ afterBackendPull: @escaping PullGate) async -> Void
    ) async {
        let pullThenOutbox = Task { @MainActor () -> PullOutcome in
            await pull()
            let outcome: PullOutcome = Task.isCancelled ? .cancelled : .completed
            await pushOutbox()
            return outcome
        }
        await withTaskCancellationHandler {
            await fetchSchool { await pullThenOutbox.value }
            await pullThenOutbox.value
        } onCancel: {
            pullThenOutbox.cancel()
        }
    }
}
