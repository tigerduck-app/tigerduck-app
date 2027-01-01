import Defaults
import Foundation
import os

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
        indicator.loadingState = signIn.isDemo ? .loaded : .offline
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
    static func schoolEvents(authService: AuthService, for signIn: SignIn) async -> [SDCalendarEvent]? {
        await authService.ensureBackendSignedIn()
        return await CalendarService.schoolEvents(for: signIn)
    }

    static func courses(_ semester: String, authService: AuthService, force: Bool = false, for signIn: SignIn) async {
        _ = await CourseFetch.fetchCourses(authService: authService, semester: semester, forceRefresh: force, for: signIn)
    }

    /// The student's own department, asked once a month. A school that answered with an error or with
    /// no department is asked again after a week, and one that was not reached with the next refresh.
    static func department(
        of studentId: String?, for signIn: SignIn, now: Date = Date(),
        fetch: (_ studentId: String) async throws -> String?
    ) async {
        guard let studentId, SchoolDepartment.isDue(after: Defaults[.schoolDepartment], now: now) else { return }
        do {
            SchoolAccountKeys.noteDepartment(try await fetch(studentId), checkedAt: now, for: signIn)
        } catch let error as SchoolServerError where error.status >= 500 {
            SchoolAccountKeys.noteDepartment(nil, checkedAt: now, for: signIn)
        } catch {
            AppLogger.network.info("student department not read: \(error, privacy: .private)")
        }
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

    private static func holdsClubFeed(_ subscriptions: ClubSubscriptions = .shared, _ people: ImportedClassTableStore = .shared) -> Bool {
        subscriptions.hasSubscriptions || people.drawn.contains { $0.penPal?.clubs.isEmpty == false }
    }

    /// Starts fetching the club activity feed and, once its `max-age` has passed, the club
    /// directory, without holding up the caller; nothing while the account subscribes to no club
    /// and no pen pal shares one. The stores are observable, so what reads them changes once the
    /// answers land.
    @discardableResult
    static func clubActivities(
        subscriptions: ClubSubscriptions = .shared, activities: ClubActivities = .shared, directory: ClubDirectory = .shared,
        people: ImportedClassTableStore = .shared
    ) -> Task<Void, Never>? {
        guard holdsClubFeed(subscriptions, people) else { return nil }
        return Task {
            async let feed: Void = activities.refresh()
            await directory.refresh()
            await feed
        }
    }

    static func courseChanges(for signIn: SignIn) async {
        _ = await CourseChangeStore.shared.refresh(for: signIn)
    }

    /// The backend pauses pen pals by the switches it holds for this device, so a read that
    /// follows a switch waits for the switch to be sent.
    static func penPals(for signIn: SignIn, after sent: Task<Void, Never>) {
        Task {
            await sent.value
            penPals(for: signIn)
        }
    }

    static func penPals(for signIn: SignIn) {
        Task { await penPalsRead(for: signIn) }
    }

    static func penPalsRead(for signIn: SignIn) async {
        // The clubs a pen pal comes to share can be the account's first reason to hold the feed.
        let heldTheFeed = holdsClubFeed()
        await PenPalRefresh.shared.refresh(for: signIn)
        if !heldTheFeed { clubActivities() }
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

    static func listedCourse(
        semester: String, courseNo: String, for signIn: SignIn,
        search: @MainActor (_ semester: String, _ courseNos: [String]) async throws -> [SDCourse] = importedCourses
    ) async -> SDCourse? {
        guard signIn.isCurrent, !signIn.isDemo else { return nil }
        do {
            let listed = try await search(semester, [courseNo]).first
            return signIn.isCurrent ? listed : nil
        } catch {
            AppLogger.breadcrumb("course not looked up: \(error)", category: "courses")
            return nil
        }
    }
}
