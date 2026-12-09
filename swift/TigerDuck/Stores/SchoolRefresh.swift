import Foundation

enum SchoolRefresh {
    /// Shows the loading state; false, with the offline error shown instead, without a network.
    /// A refresh that was cancelled, or whose sign-in ended, shows neither.
    static func begin(
        for signIn: SignIn, on indicator: any LoadingIndicator = NTUSTSessionManager.shared,
        isReachable: () async -> Bool = { await NetworkMonitor.shared.isReachable() }
    ) async -> Bool {
        indicator.loadingState = .loading
        let starts = indicator.loadingStarts
        if await TransientRetry.reachable(isReachable) { return true }
        if !Task.isCancelled { showOffline(for: signIn, on: indicator) }
        if indicator.loadingStarts == starts, indicator.loadingState == .loading { indicator.loadingState = .loaded }
        return false
    }

    /// The demo shows its bundled data as loaded, replacing an error an earlier account left, since
    /// `DemoRequestRefusal` refuses its every request, the reachability probe's too.
    static func showOffline(for signIn: SignIn, on indicator: any LoadingIndicator = NTUSTSessionManager.shared) {
        guard signIn.isCurrent else { return }
        indicator.loadingState = signIn.isDemo ? .loaded : .error(String(localized: "error_network_unavailable"))
    }

    static func end() {
        NTUSTSessionManager.shared.loadingState = .loaded
    }

    static func dropMoodleCourses() {
        MoodleEnrolledCoursesService.dropSharedAnswer()
    }

    @discardableResult
    static func assignments(authService: AuthService, for signIn: SignIn) async -> [SDAssignment] {
        await AssignmentFetch.fetchAssignments(authService: authService, recheckSubmissions: true, for: signIn)
    }

    static func moodleEvents(authService: AuthService, for signIn: SignIn) async -> [SDCalendarEvent] {
        await assignments(authService: authService, for: signIn).compactMap(AssignmentRecords.moodleCalendarEvent)
    }

    /// The school calendar's events; nil when the fetch fails.
    static func schoolEvents() async -> [SDCalendarEvent]? {
        await CalendarService.fetchAndParseICS()
    }

    static func courses(_ semester: String, authService: AuthService, force: Bool = false, for signIn: SignIn) async {
        _ = await CourseFetch.fetchCourses(authService: authService, semester: semester, forceRefresh: force, for: signIn)
    }

    static func missingTerms(authService: AuthService, for signIn: SignIn) async {
        await CourseFetch.warmAllSemesterCaches(authService: authService, for: signIn)
    }

    static func userAddedCourses(_ semester: String, for signIn: SignIn) async {
        _ = await CourseDetails.refreshUserAddedCourses(semester: semester, for: signIn)
    }

    static func coursesMissingClassroom(_ semester: String, for signIn: SignIn) async {
        _ = await CourseDetails.refreshCoursesMissingClassroom(semester: semester, for: signIn)
    }

    /// Starts fetching the club activity feed and, once its `max-age` has passed, the club
    /// directory, without holding up the caller; nothing while the account subscribes to no club.
    /// The stores are observable, so what reads them changes once the answers land.
    @discardableResult
    static func clubActivities(
        subscriptions: ClubSubscriptions = .shared, activities: ClubActivities = .shared, directory: ClubDirectory = .shared
    ) -> Task<Void, Never>? {
        guard subscriptions.hasSubscriptions else { return nil }
        return Task {
            async let feed: Void = activities.refresh()
            await directory.refresh()
            await feed
        }
    }

    static func courseChanges(for signIn: SignIn) async {
        _ = await CourseChangeStore.shared.refresh(for: signIn)
    }

    static func penPals(for signIn: SignIn) {
        Task { await PenPalRefresh.shared.refresh(for: signIn) }
    }

    /// Starts refreshing the student's course changes and the subscribed clubs' activities, on the
    /// first load and on every return to the app. Both name the copy the app
    /// holds, so an unchanged feed is answered without its content. Returns the club fetch, if one
    /// started.
    @discardableResult
    static func backendFeeds(
        for signIn: SignIn,
        courseChanges: CourseChangeStore = .shared,
        subscriptions: ClubSubscriptions = .shared, activities: ClubActivities = .shared, directory: ClubDirectory = .shared
    ) -> Task<Void, Never>? {
        Task { await courseChanges.refresh(for: signIn) }
        penPals(for: signIn)
        return clubActivities(subscriptions: subscriptions, activities: activities, directory: directory)
    }

    static func languageChanged() {
        CourseFetch.handleLanguageChange()
    }

    /// An imported term's courses looked up again; nil when the lookup fails.
    static func importedTerm(semester: String, courseNos: [String], current: [SDCourse]) async -> [SDCourse]? {
        await CourseDetails.refreshImportedCourses(semester: semester, courseNos: courseNos, current: current)
    }

    static func importedCourses(semester: String, courseNos: [String]) async throws -> [SDCourse] {
        try await CourseDetails.importedCourses(semester: semester, courseNos: courseNos)
    }
}
