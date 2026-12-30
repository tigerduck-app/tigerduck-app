import Foundation
import os

enum InboxRefresh {
    private static let notificationsPolicy = FreshnessPolicy(lifetime: 5 * 60)
    private static let gradesPolicy = FreshnessPolicy(lifetime: 30 * 60)
    private static let gradesPullPolicy = FreshnessPolicy(lifetime: 5 * 60)
    private static var gradesAskedAt = SignInBound<Date?>(empty: nil)

    static func start(auth: AuthService, for signIn: SignIn, force: Bool = false) {
        InboxStore.shared.holdNews()
        Task {
            await run(auth: auth, for: signIn, force: force)
            InboxStore.shared.releaseNews()
        }
    }

    static func run(auth: AuthService, for signIn: SignIn, force: Bool = false) async {
        InboxStore.shared.holdNews()
        defer { InboxStore.shared.releaseNews() }
        InboxStore.shared.loadIfUnread()
        guard !signIn.isDemo, let studentId = auth.storedStudentId, let password = auth.storedPassword else { return }
        async let grades: Void = grades(studentId: studentId, password: password, for: signIn, force: force)
        do {
            try await notifications(for: signIn, force: force)
        } catch {
            AppLogger.network.info("notifications not read: \(error, privacy: .private)")
        }
        await grades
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

        var courses: [Int: InboxItem.Course] = [:]
        if new.contains(where: { $0.inboxContent(isNewsForum: isNewsForum) != nil }) {
            for course in try await enrolled() { courses[course.id] = InboxItem.Course(course) }
        }
        store.note(listed, courses: courses, isNewsForum: isNewsForum, now: now, for: signIn)
    }

    private static func notifications(for signIn: SignIn, force: Bool) async throws {
        let tokens = MoodleWebserviceClient.TokenSource.keychain(for: signIn).bound(to: signIn).withoutRenewal
        try await notifications(for: signIn, force: force) {
            try await MoodleNotificationListService.latest(for: signIn, under: $0)
        } forums: { courseIds in
            try await MoodleWebserviceClient.withRenewingToken(tokens) {
                try await MoodleForumService.forums(courseIds: courseIds, token: $0)
            }
        } enrolled: {
            try await MoodleEnrolledCoursesService.fetchEnrolled(for: signIn, renewsToken: false)
        }
    }

    /// Whether to ask for the grades now. A yes counts as asked, however the request then ends.
    static func takesGradesTurn(
        force: Bool, now: Date = Date(), askedAt: inout SignInBound<Date?>, keptSince: Date?, for signIn: SignIn
    ) -> Bool {
        guard (force ? gradesPullPolicy : gradesPolicy).isDue(after: askedAt.value, now: now),
              (force ? gradesPullPolicy : NTUSTScoreService.scoreReportFreshness).isDue(after: keptSince, now: now)
        else { return false }
        askedAt.set(now, for: signIn)
        return true
    }

    /// Without a password post, so only while the school still takes the kept session.
    private static func grades(studentId: String, password: String, for signIn: SignIn, force: Bool) async {
        let reports = ScoreReports()
        let keptSince = reports.cached(studentId: studentId)?.cachedAt
        guard takesGradesTurn(force: force, askedAt: &gradesAskedAt, keptSince: keptSince, for: signIn) else { return }
        do {
            _ = try await reports.fetch(
                studentId: studentId, password: password, force: force, postsPassword: false, for: signIn
            )
        } catch {
            AppLogger.network.info("grades not read: \(error, privacy: .private)")
        }
    }
}
