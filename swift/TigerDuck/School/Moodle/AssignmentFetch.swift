import Defaults
import Foundation

enum PullOutcome { case completed, cancelled }

typealias PullGate = @MainActor () async -> PullOutcome

private final class AssignmentRound {
    let signIn: SignIn
    let rechecks: Bool
    var task: Task<Void, Never>?
    var assignments: [SDAssignment] = []
    var gates: [PullGate] = []

    init(signIn: SignIn, rechecks: Bool) {
        self.signIn = signIn
        self.rechecks = rechecks
    }

    func firstCompletedPull() async -> PullOutcome {
        var next = 0
        while next < gates.count {
            if await gates[next]() == .completed { return .completed }
            next += 1
        }
        return .cancelled
    }
}

final class AssignmentRounds {
    static let shared = AssignmentRounds()

    fileprivate var running: AssignmentRound?
    var statusAskedAt: [String: ContinuousClock.Instant] = [:]
}

/// The one writer of the cached Moodle assignments: a round from `fetchAssignments`, or a status
/// the assignment page fetched through `takeSubmissionStatus`.
enum AssignmentFetch {

    /// Runs one round at a time for every caller. A round rebuilds the calendar's Moodle rows and
    /// stamps `schoolDataSyncedAt`, which the sync status popup shows. Only a pull, or Refresh on
    /// the Mac, passes `recheckSubmissions: true`.
    static func fetchAssignments(
        authService: AuthService, recheckSubmissions: Bool = false,
        afterBackendPull: @escaping PullGate = { .completed }, for signIn: SignIn
    ) async -> [SDAssignment] {
        guard !signIn.isDemo else { return AssignmentStore.shared.loadAssignments() }
        return await sharedRound(signIn: signIn, rechecks: recheckSubmissions, afterBackendPull: afterBackendPull) { firstCompletedPull in
            await runAssignmentRound(
                authService: authService, recheckSubmissions: recheckSubmissions, afterBackendPull: firstCompletedPull,
                signIn: signIn
            )
        }
    }

    static func sharedRound(
        signIn: SignIn,
        rechecks: Bool,
        rounds: AssignmentRounds = .shared,
        afterBackendPull: @escaping PullGate = { .completed },
        run: @escaping @MainActor (_ firstCompletedPull: @escaping PullGate) async -> [SDAssignment]
    ) async -> [SDAssignment] {
        var waitedFor: AssignmentRound?
        while let round = rounds.running, round.signIn.isCurrent, signIn.isCurrent, round !== waitedFor {
            round.gates.append(afterBackendPull)
            await round.task?.value
            if round.rechecks || !rechecks { return answer(round, for: signIn) }
            waitedFor = round
        }
        guard signIn.isCurrent else { return AssignmentStore.shared.loadAssignments() }
        let round = AssignmentRound(signIn: signIn, rechecks: rechecks)
        round.gates = [afterBackendPull]
        round.task = Task { round.assignments = await run { await round.firstCompletedPull() } }
        rounds.running = round
        await round.task?.value
        if rounds.running === round { rounds.running = nil }
        return answer(round, for: signIn)
    }

    private static func answer(_ round: AssignmentRound, for signIn: SignIn) -> [SDAssignment] {
        signIn.isCurrent ? round.assignments : AssignmentStore.shared.loadAssignments()
    }

    static let foregroundRefreshInterval: TimeInterval = 60

    private static var lastForegroundAttempt: Date?

    static func isForegroundRefreshDue(syncedAt: Date?, lastAttempt: Date?, now: Date) -> Bool {
        let policy = FreshnessPolicy(lifetime: foregroundRefreshInterval)
        return [syncedAt, lastAttempt].allSatisfy { policy.isDue(after: $0, now: now) }
    }

    static func refreshAssignmentsIfDue(
        authService: AuthService, afterBackendPull: @escaping PullGate = { .completed }, for signIn: SignIn
    ) async {
        let now = Date()
        guard authService.storedStudentId != nil,
              isForegroundRefreshDue(
                syncedAt: Defaults[.schoolDataSyncedAt], lastAttempt: lastForegroundAttempt, now: now
              ),
              await NetworkMonitor.shared.isReachable() else { return }
        lastForegroundAttempt = now
        let manager = NTUSTSessionManager.shared
        let showsProgress = manager.loadingState == .idle || manager.loadingState == .loaded
        if showsProgress { manager.loadingState = .loading }
        let starts = manager.loadingStarts
        _ = await fetchAssignments(authService: authService, afterBackendPull: afterBackendPull, for: signIn)
        if showsProgress, manager.loadingStarts == starts { manager.loadingState = .loaded }
    }

    static func cancelAssignmentRound() {
        AssignmentRounds.shared.running?.task?.cancel()
        AssignmentRounds.shared.running = nil
    }

    private static func runAssignmentRound(
        authService: AuthService, recheckSubmissions: Bool, afterBackendPull: PullGate, signIn: SignIn
    ) async -> [SDAssignment] {
        guard let account = authService.storedStudentId,
              authService.storedPassword != nil else {
            return AssignmentStore.shared.loadAssignments()
        }

        do {
            let currentSemester = CourseSelectionService.currentSemesterCode()
            let currentCourses = CourseStore.shared.loadCourses(semester: currentSemester)

            // Most rounds find the courses of the last one, so their assignments are asked for meanwhile.
            let knownIds = CourseLookup.moodleCourseIds(semester: currentSemester)
            async let earlyRecords = try? MoodleAssignmentService.fetchAssignments(
                courseIds: knownIds, tokens: .keychain(for: signIn).withoutRenewal
            )

            let moodleEnrolled = try await TransientRetry.run(for: .moodle) {
                #if DEBUG
                try await ServerFailureSimulator.shared.check(.moodle)
                #endif
                return try await MoodleEnrolledCoursesService.fetchEnrolled(for: signIn)
            }
            if !Task.isCancelled {
                CourseLookup.replaceMoodleCourseIds(of: moodleEnrolled, for: signIn)
            }

            let localCourseNos = Set(currentCourses.map(\.courseNo)).union(
                CourseStore.shared.loadUserAddedCourses(semester: currentSemester).map(\.courseNo)
            )
            var currentCourseNos = Set(currentCourses.map(\.courseNo))
            for mc in moodleEnrolled where mc.semester == currentSemester && !mc.courseNo.isEmpty {
                currentCourseNos.insert(mc.courseNo)
            }
            let relevantCourses: [MoodleEnrolledCourse]
            if currentCourseNos.isEmpty {
                relevantCourses = moodleEnrolled.filter { $0.semester == currentSemester }
            } else {
                relevantCourses = AssignmentRecords.coursesForTerm(
                    moodleEnrolled.filter { currentCourseNos.contains($0.courseNo) },
                    semester: currentSemester
                )
            }
            let relevantMoodleCourseIds = relevantCourses.map(\.id)
            guard !relevantMoodleCourseIds.isEmpty else {
                if !moodleEnrolled.isEmpty { InboxStore.shared.note(courses: [], for: signIn) }
                if !moodleEnrolled.isEmpty { SchoolAccountKeys.noteSchoolDataSynced(for: signIn) }
                return AssignmentStore.shared.loadAssignments()
            }

            let recordsOfKnown = await earlyRecords
            let idsToFetch = relevantMoodleCourseIds.filter { recordsOfKnown == nil || !knownIds.contains($0) }
            let records = try await (recordsOfKnown ?? []).filter { relevantMoodleCourseIds.contains($0.courseId) }
                + TransientRetry.run(for: .moodle) {
                    try await MoodleAssignmentService.fetchAssignments(courseIds: idsToFetch, tokens: .keychain(for: signIn))
                }
            let moodleCoursesById = Dictionary(
                uniqueKeysWithValues: relevantCourses.map { ($0.id, $0) }
            )
            let courseNoByMoodleId = Dictionary(
                uniqueKeysWithValues: relevantCourses.map {
                    ($0.id, AssignmentRecords.assignmentCourseNo(for: $0, localCourseNos: localCourseNos))
                }
            )

            let cachedAssignments = AssignmentStore.shared.loadAssignments()
            let confirmed = recheckSubmissions ? [:] : AssignmentRecords.confirmedSubmissions(in: cachedAssignments)
            let closed = AssignmentStore.shared.loadClosedUnsubmittedAssignments()
            let recordsToAsk = AssignmentRecords.recordsToAskAbout(
                records, confirmed: confirmed, closed: recheckSubmissions ? [:] : closed
            )
            let askedAt = Date()
            let answers = await AssignmentAnswers.askStatuses(of: recordsToAsk) {
                try await MoodleAssignmentService.fetchSubmissionStatuses(assignIds: $0, for: signIn)
            }
            let statuses = answers.mapValues(\.status)
            guard await afterBackendPull() == .completed else { return AssignmentStore.shared.loadAssignments() }

            let freshAssignments = AssignmentRecords.assignments(
                from: records,
                moodleCoursesById: moodleCoursesById,
                courseNoByMoodleId: courseNoByMoodleId,
                statuses: statuses,
                confirmed: confirmed,
                extensions: Dictionary(
                    cachedAssignments.compactMap { a in a.extensionDueDate.map { (a.assignmentId, $0) } },
                    uniquingKeysWith: { first, _ in first }
                ),
                marks: AssignmentStore.shared.assignmentMarks(semester: currentSemester)
            )

            let assignmentsToPersist: [SDAssignment]
            if statuses.count < recordsToAsk.count {
                assignmentsToPersist = AssignmentRecords.preserveCompletionState(
                    freshAssignments: freshAssignments,
                    cachedAssignments: cachedAssignments,
                    answeredIds: Set(statuses.keys.map(String.init))
                )
            } else {
                assignmentsToPersist = freshAssignments
            }

            let persisted = AssignmentAnswers.persistRound(
                assignmentsToPersist,
                records: records,
                closed: AssignmentRecords.closedUnsubmitted(records: records, statuses: statuses, askedAt: askedAt, kept: closed),
                answered: answers.mapValues(\.askedAt),
                account: account,
                fetchedAt: askedAt,
                assignments: .shared,
                moodle: .shared,
                for: signIn
            )
            if persisted {
                InboxStore.shared.note(assignmentsToPersist, records: records, for: signIn)
                InboxStore.shared.note(courses: relevantCourses, for: signIn)
                if statuses.count == recordsToAsk.count { SchoolAccountKeys.noteSchoolDataSynced(for: signIn) }
                AssignmentAnswers.uploadForReminders(assignmentsToPersist, for: signIn)
            }
            await MainActor.run { CourseFetch.record(.ok, for: .moodle, round: signIn) }
            return assignmentsToPersist
        } catch {
            await MainActor.run {
                let note = (error as? MoodleWebserviceError) == .siteMaintenance ? error.localizedDescription : nil
                CourseFetch.record(.failed, for: .moodle, note: note, round: signIn)
                AppLogger.captureError(error, context: ["bridge": "fetchAssignments"])
            }
            return AssignmentStore.shared.loadAssignments()
        }
    }

    /// Waits out a running round, keeps the newest answer by `askedAt` and leaves
    /// `schoolDataSyncedAt` alone.
    @discardableResult
    static func takeSubmissionStatus(
        _ status: MoodleSubmissionStatus,
        askedAt: ContinuousClock.Instant,
        assignments cache: AssignmentStore,
        rounds: AssignmentRounds = .shared,
        for signIn: SignIn
    ) async -> Bool {
        var waitedFor: AssignmentRound?
        while let round = rounds.running, round !== waitedFor {
            await round.task?.value
            waitedFor = round
        }
        let id = String(status.assignId)
        guard !Task.isCancelled, signIn.isCurrent, rounds.statusAskedAt[id].map({ $0 < askedAt }) ?? true else { return false }
        rounds.statusAskedAt[id] = askedAt
        let assignments = cache.loadAssignments()
        guard let assignment = assignments.first(where: { $0.assignmentId == id }) else { return false }
        let dueBefore = assignment.dueDate
        let extensionBefore = assignment.extensionDueDate
        assignment.extend(to: status.extensionDueDate)
        guard assignment.isCompleted != status.isDone || assignment.submittedAt != status.doneAt
            || assignment.dueDate != dueBefore || assignment.extensionDueDate != extensionBefore else { return false }
        assignment.isCompleted = status.isDone
        assignment.submittedAt = status.doneAt
        guard cache.saveAssignments(assignments, for: signIn) else { return false }
        if assignment.dueDate != dueBefore {
            AssignmentAnswers.saveMoodleCalendarEvents(of: assignments, in: cache, for: signIn)
        }
        // An extension ahead takes submissions past the cutoff, so rounds ask about it again.
        if let extended = status.extensionDueDate, extended > Date() {
            var closed = cache.loadClosedUnsubmittedAssignments()
            if closed.removeValue(forKey: id) != nil { cache.replaceClosedUnsubmittedAssignments(closed, for: signIn) }
        }
        AssignmentAnswers.uploadForReminders(assignments, for: signIn)
        return true
    }
}
