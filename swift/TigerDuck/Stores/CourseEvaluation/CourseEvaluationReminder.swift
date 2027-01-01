import Defaults
import Foundation

/// What the school's course evaluation list last showed, for the red dot on its card and tab.
nonisolated struct CourseEvaluationCheck: Codable, Equatable, Sendable, Defaults.Serializable {
    enum Outcome: Codable, Equatable, Sendable {
        case pending(Int)
        case allDone
        case noList
    }

    static let pendingDotLifetime = FreshnessPolicy(lifetime: 3 * 24 * 60 * 60)
    static let allDoneLifetime = FreshnessPolicy(lifetime: 3 * 24 * 60 * 60)
    static let noListLifetime = FreshnessPolicy(lifetime: 24 * 60 * 60)

    let outcome: Outcome
    let readStartedAt: Date

    /// Every course done counts only on a list that has courses; an empty one, as between terms,
    /// says nothing about the next.
    init(_ list: CourseEvaluationList?, readStartedAt: Date) {
        let left = list?.courses.filter(\.isPending).count ?? 0
        if let list, !list.courses.isEmpty {
            outcome = left > 0 ? .pending(left) : .allDone
        } else {
            outcome = .noList
        }
        self.readStartedAt = readStartedAt
    }

    func showsDot(now: Date = Date()) -> Bool {
        if case .pending = outcome { !Self.pendingDotLifetime.isDue(after: readStartedAt, now: now) } else { false }
    }

    func isFresh(now: Date) -> Bool {
        switch outcome {
        case .allDone: !Self.allDoneLifetime.isDue(after: readStartedAt, now: now)
        case .noList: !Self.noListLifetime.isDue(after: readStartedAt, now: now)
        case .pending: false
        }
    }
}

@MainActor
enum CourseEvaluationReminder {
    static let attemptPolicy = FreshnessPolicy(lifetime: 30 * 60)

    /// A count: SwiftUI can show the pushed form before or after the list beneath it disappears.
    private(set) static var screensOpen = 0
    private static var running: (id: UUID, task: Task<Void, Never>)?

    /// A result whose read began before the stored one's is dropped, so a check that started
    /// before a post cannot bring back a course the post finished.
    static func record(_ list: CourseEvaluationList?, readStartedAt: Date, for signIn: SignIn, now: Date = Date()) {
        guard signIn.isCurrent, !signIn.isDemo else { return }
        if let stored = Defaults[.courseEvaluationCheck], stored.readStartedAt > readStartedAt, stored.readStartedAt <= now {
            return
        }
        Defaults[.courseEvaluationCheck, for: signIn] = CourseEvaluationCheck(list, readStartedAt: readStartedAt)
        forgetPendingIfPasswordRefused(for: signIn)
    }

    static func check(auth: AuthService, for signIn: SignIn, manual: Bool, now: Date = Date()) {
        guard signIn.isCurrent, mayCheck(auth: auth, signIn: signIn),
              let studentId = auth.storedStudentId, let password = auth.storedPassword else { return }
        let attempted = Defaults[.courseEvaluationCheckAttemptedAt]
        guard isDue(stored: Defaults[.courseEvaluationCheck], lastAttempt: attempted, manual: manual, now: now) else { return }
        let id = UUID()
        let task = Task {
            defer { if running?.id == id { running = nil } }
            guard await NetworkMonitor.shared.isReachable(), signIn.isCurrent else { return }
            Defaults[.courseEvaluationCheckAttemptedAt, for: signIn] = now
            let site = CourseEvaluationSite(
                session: NTUSTSessionManager.shared.session, studentId: studentId, password: password, signIn: signIn
            )
            let started = Date()
            do {
                let list = try await site.openList()
                record(list, readStartedAt: started, for: signIn)
            } catch {}
        }
        running = (id, task)
    }

    /// No check runs until the school takes the password again, so nothing else would clear the dot of
    /// a read made before the refusal.
    static func forgetPendingIfPasswordRefused(for signIn: SignIn) {
        guard let refusedAt = SchoolPasswordPosts.storedPasswordRefusals.last, let stored = Defaults[.courseEvaluationCheck],
              case .pending = stored.outcome, stored.readStartedAt < refusedAt else { return }
        Defaults[.courseEvaluationCheck, for: signIn] = nil
    }

    static func dotTab(in tabs: [AppFeature]) -> AppFeature {
        tabs.contains(.courseEvaluation) ? .courseEvaluation : .more
    }

    static func isDue(stored: CourseEvaluationCheck?, lastAttempt: Date?, manual: Bool = false, now: Date) -> Bool {
        if manual, stored?.showsDot(now: now) == true { return true }
        return (manual || stored?.isFresh(now: now) != true) && attemptPolicy.isDue(after: lastAttempt, now: now)
    }

    static func screenAppeared() { screensOpen += 1 }
    static func screenDisappeared() { screensOpen = max(0, screensOpen - 1) }

    /// The evaluation page's read, after any check under way, so the two never replace each
    /// other's cookies with the school.
    static func openList(on site: CourseEvaluationSite) async throws -> CourseEvaluationList? {
        await running?.task.value
        let started = noteAttempt(for: site.signIn)
        let list = try await site.openList()
        record(list, readStartedAt: started, for: site.signIn)
        return list
    }

    static func list(_ term: CourseEvaluationTerm, on site: CourseEvaluationSite) async throws -> CourseEvaluationList {
        let started = noteAttempt(for: site.signIn)
        let list = try await site.list(term)
        record(list, readStartedAt: started, for: site.signIn)
        return list
    }

    static func submit(
        _ body: String, of form: CourseEvaluationForm, before: CourseEvaluationList, on site: CourseEvaluationSite
    ) async -> (outcome: CourseEvaluationOutcome, list: CourseEvaluationList?) {
        _ = noteAttempt(for: site.signIn)
        let answer = await site.submit(body, of: form, before: before)
        if let list = answer.list { record(list, readStartedAt: answer.listReadStartedAt, for: site.signIn) }
        return (answer.outcome, answer.list)
    }

    private static func noteAttempt(for signIn: SignIn) -> Date {
        let now = Date()
        Defaults[.courseEvaluationCheckAttemptedAt, for: signIn] = now
        return now
    }

    static func forgetAccount() {
        running?.task.cancel()
        running = nil
        Defaults.reset(.courseEvaluationCheck, .courseEvaluationCheckAttemptedAt)
    }

    static func mayCheck(auth: AuthService, signIn: SignIn) -> Bool {
        !signIn.isDemo && running == nil && screensOpen == 0 && Defaults[.hasCompletedOnboarding]
            && CourseEvaluationClaims.shared.courses.isEmpty && !auth.isLoggingIn
            && SchoolPasswordPosts.storedPasswordRefusals.count == 0
    }
}
