import Foundation
import os

enum InboxRefresh {
    private static let notificationsPolicy = FreshnessPolicy(lifetime: 5 * 60)

    enum GradesCheck {
        case inApp, pull, background

        var policy: FreshnessPolicy {
            switch self {
            case .inApp: FreshnessPolicy(lifetime: 30 * 60)
            case .pull: FreshnessPolicy(lifetime: 5 * 60)
            case .background: FreshnessPolicy(lifetime: 6 * 3600)
            }
        }
    }

    private(set) static var started: Task<Void, Never>?

    static func start(auth: AuthService, for signIn: SignIn, force: Bool = false) {
        InboxStore.shared.holdNews()
        started = Task {
            await run(auth: auth, for: signIn, force: force)
            InboxStore.shared.releaseNews()
        }
    }

    static func run(auth: AuthService, for signIn: SignIn, force: Bool = false) async {
        InboxStore.shared.holdNews()
        defer { InboxStore.shared.releaseNews() }
        InboxStore.shared.loadIfUnread()
        guard !signIn.isDemo, auth.hasStoredCredentials else { return }
        async let grades: Void = grades(auth: auth, for: signIn, force ? .pull : .inApp)
        await notifications(for: signIn, force: force)
        await grades
    }

    /// Asks for what a locked phone lets the app ask for, and returns once iOS has the banner.
    static func runInBackground(auth: AuthService, for signIn: SignIn) async {
        guard InboxNotifier.wantsBackgroundCheck, !signIn.isDemo, await NotificationPermission.isGranted() else { return }
        InboxStore.shared.holdNews()
        InboxStore.shared.keepChoices(for: signIn)
        async let grades: Void = grades(auth: auth, for: signIn, .background)
        async let notifications: Void = notifications(for: signIn, force: false)
        await assignments(for: signIn)
        await notifications
        await grades
        // iOS suspends the app right after a run expired, which could end it with a notification on its way.
        InboxStore.shared.releaseNews(tells: !Task.isCancelled)
        await InboxNotifier.delivery?.value
    }

    static func pull(auth: AuthService, for signIn: SignIn) async {
        TransientRetry.hurry()
        guard await SchoolRefresh.begin(for: signIn) else { return }
        InboxStore.shared.holdNews()
        defer { InboxStore.shared.releaseNews() }
        SchoolRefresh.dropMoodleCourses()
        async let inbox: Void = run(auth: auth, for: signIn, force: true)
        await SchoolRefresh.assignments(authService: auth, for: signIn)
        await inbox
        SchoolRefresh.end()
    }

    static func notifications(
        for signIn: SignIn, force: Bool, in store: InboxStore = .shared, now: Date = Date(),
        latest: (FreshnessPolicy) async throws -> [MoodleNotification],
        forums: (_ courseIds: [Int]) async throws -> [MoodleForum],
        enrolled: () async throws -> [MoodleEnrolledCourse]
    ) async throws {
        guard force || notificationsPolicy.isDue(after: store.document.lastRead(of: .moodleNotifications), now: now) else { return }
        let listed = try await latest(force ? FreshnessPolicy(lifetime: 0) : MoodleNotificationListService.answerFreshness)

        let document = store.document
        let new = listed.filter { !document.hasSeen($0.key, from: .moodleNotifications) }

        var isNewsForum = document.isNewsForum
        let unknown = new.filter { $0.forumId.map { isNewsForum[$0] == nil } ?? false }
        let courseIds = Set(unknown.compactMap(\.courseId)).sorted()
        if !courseIds.isEmpty {
            let found = Dictionary(try await forums(courseIds).map { ($0.id, $0.isNews) }, uniquingKeysWith: { first, _ in first })
            isNewsForum.merge(found) { _, new in new }
        }

        var courses = document.courses
        let listing = new.filter { $0.inboxContent(isNewsForum: isNewsForum) != nil }
        if listing.contains(where: { $0.courseId.map { courses[$0] == nil } ?? false }) {
            for course in try await enrolled() where courses[course.id] == nil { courses[course.id] = InboxItem.Course(course) }
        }
        store.note(listed, courses: courses, isNewsForum: isNewsForum, now: now, for: signIn)
    }

    private static func notifications(for signIn: SignIn, force: Bool) async {
        let tokens = tokens(for: signIn)
        do {
            try await notifications(for: signIn, force: force) {
                try await MoodleNotificationListService.latest(for: signIn, under: $0)
            } forums: { courseIds in
                try await MoodleWebserviceClient.withRenewingToken(tokens) {
                    try await MoodleForumService.forums(courseIds: courseIds, token: $0)
                }
            } enrolled: {
                try await MoodleEnrolledCoursesService.fetchEnrolled(for: signIn, renewsToken: false)
            }
        } catch {
            AppLogger.network.info("notifications not read: \(error, privacy: .private)")
        }
    }

    /// Asks for the assignments alone, not for what was handed in, and only once a round of the open
    /// app has listed what is no news.
    static func assignments(
        for signIn: SignIn, in store: InboxStore = .shared, now: Date = Date(),
        records: (_ courseIds: [Int]) async throws -> [MoodleAssignmentRecord]
    ) async throws {
        let courseIds = store.document.courses.keys.sorted()
        guard !courseIds.isEmpty, store.document.lastRead(of: .assignments) != nil else { return }
        store.note(try await records(courseIds), now: now, for: signIn)
    }

    private static func assignments(for signIn: SignIn) async {
        let tokens = tokens(for: signIn)
        do {
            try await assignments(for: signIn) {
                try await MoodleAssignmentService.fetchAssignments(courseIds: $0, tokens: tokens)
            }
        } catch {
            AppLogger.network.info("assignments not read: \(error, privacy: .private)")
        }
    }

    private static func tokens(for signIn: SignIn) -> MoodleWebserviceClient.TokenSource {
        .keychain(for: signIn).bound(to: signIn).withoutRenewal
    }

    /// Whether to ask for the grades now. A yes counts as asked, however the request then ends. Only a
    /// pull asks while the kept report is less than a day old.
    static func takesGradesTurn(
        _ check: GradesCheck, now: Date = Date(), in store: InboxStore = .shared, keptSince: Date?, for signIn: SignIn
    ) -> Bool {
        let keptPolicy = check == .pull ? check.policy : NTUSTScoreService.scoreReportFreshness
        guard check.policy.isDue(after: store.document.gradesAskedAt, now: now), keptPolicy.isDue(after: keptSince, now: now)
        else { return false }
        store.update(for: signIn) { $0.gradesAskedAt = now }
        return true
    }

    /// Without a password post, so only while the school still takes the kept session. A locked phone
    /// hands out no student id.
    private static func grades(auth: AuthService, for signIn: SignIn, _ check: GradesCheck) async {
        guard let studentId = auth.storedStudentId, let password = auth.storedPassword else { return }
        let reports = ScoreReports()
        let keptSince = reports.cached(studentId: studentId)?.cachedAt
        guard takesGradesTurn(check, keptSince: keptSince, for: signIn) else { return }
        do {
            _ = try await reports.fetch(
                studentId: studentId, password: password, force: check == .pull, postsPassword: false, for: signIn
            )
        } catch {
            AppLogger.network.info("grades not read: \(error, privacy: .private)")
        }
    }
}
