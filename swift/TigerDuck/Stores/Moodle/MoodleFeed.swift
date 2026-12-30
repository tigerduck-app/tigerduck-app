import Foundation
import Observation

struct MoodleCacheContext {
    let account: String
    let cache: MoodleFiles
    var assignments: AssignmentStore = .shared
    let signIn: SignIn
    var now: () -> Date = { Date() }

    static func signedIn(_ authService: AuthService, for signIn: SignIn, cache: MoodleFiles = .shared) -> MoodleCacheContext? {
        guard let account = authService.storedStudentId else { return nil }
        return MoodleCacheContext(account: account, cache: cache, signIn: signIn)
    }

    func save<Value: Codable>(_ value: Value, fetchedAt: Date, name: String) {
        cache.saveMoodleData(value, fetchedAt: fetchedAt, name: name, account: account, for: signIn)
    }
}

nonisolated protocol MoodleMemoryOnly {
    var staysInMemory: Bool { get }
}

/// What a Moodle page's status dot shows: its own feed's refresh and outcome.
struct MoodleLoad: Equatable {
    var isRefreshing = false
    var status = ServerStatus.unknown
}

@Observable
@MainActor
final class MoodleFeed<Value: Codable & Sendable> {
    let ttl: TimeInterval
    private(set) var value: Value?
    private(set) var fetchedAt: Date?
    private(set) var isRefreshing = false
    private(set) var status: ServerStatus = .unknown
    private(set) var failure: (any Error)?
    private(set) var failureCount = 0

    var load: MoodleLoad { MoodleLoad(isRefreshing: isRefreshing, status: status) }

    private struct Copy {
        let name: String
        let context: MoodleCacheContext
        var askedAt: ContinuousClock.Instant?

        var storedWasAskedLater: Bool {
            guard let stored = context.cache.moodleDataAskedAt[name] else { return false }
            return askedAt.map { stored > $0 } ?? true
        }

        func load() -> (value: Value, fetchedAt: Date)? {
            context.cache.loadMoodleData(Value.self, name: name, account: context.account)
        }

        func save(_ value: Value, fetchedAt: Date, askedAt: ContinuousClock.Instant? = nil) {
            guard (value as? any MoodleMemoryOnly)?.staysInMemory != true else { return }
            if let askedAt { context.cache.moodleDataAskedAt[name] = askedAt }
            context.save(value, fetchedAt: fetchedAt, name: name)
        }

        func askAgainAtNextOpening() {
            if let stored = load() { save(stored.value, fetchedAt: .distantPast) }
        }
    }

    @ObservationIgnored private var copy: Copy
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var edits = EditToken()

    private var context: MoodleCacheContext { copy.context }
    private var storedEdits: EditToken { context.cache.moodleDataEdits[copy.name, default: EditToken()] }

    init(cacheName: String, ttl: TimeInterval, context: MoodleCacheContext) {
        copy = Copy(name: cacheName, context: context, askedAt: context.cache.moodleDataAskedAt[cacheName])
        self.ttl = ttl
        if let cached = copy.load() {
            value = cached.value
            fetchedAt = cached.fetchedAt
            if MoodleRefreshTimer.wait(fetchedAt: cached.fetchedAt, lastTry: nil, ttl: ttl, now: context.now()) > 0 {
                status = .ok
            }
        }
    }

    func refresh(_ fetch: @escaping @Sendable () async throws -> Value) async {
        if let running {
            await running.value
            return
        }
        let task = Task { await run(fetch) }
        running = task
        await task.value
        if running == task { running = nil }
    }

    func cancelRefresh() { running?.cancel() }

    func refreshAfterSiteChange(_ fetch: @escaping @Sendable () async throws -> Value) async {
        if let earlier = running {
            await earlier.value
            if running == earlier { running = nil }
        }
        await refresh(fetch)
    }

    func applyDerived(_ change: (inout Value) -> Void) {
        guard var changed = value, let fetchedAt, context.signIn.isCurrent else { return }
        change(&changed)
        value = changed
        if copy.storedWasAskedLater, var stored = copy.load() {
            change(&stored.value)
            copy.save(stored.value, fetchedAt: stored.fetchedAt)
        } else {
            copy.save(changed, fetchedAt: fetchedAt)
        }
    }

    func applyUserEdit(_ change: (inout Value) -> Void) {
        guard value != nil, fetchedAt != nil, context.signIn.isCurrent else { return }
        edits.recordUserEdit()
        context.cache.moodleDataEdits[copy.name, default: EditToken()].recordUserEdit()
        let mayAlreadyHoldTheEdit = copy.storedWasAskedLater
        applyDerived(change)
        if mayAlreadyHoldTheEdit { copy.askAgainAtNextOpening() }
    }

    private func run(_ fetch: @Sendable () async throws -> Value) async {
        isRefreshing = true
        defer { isRefreshing = false }
        let started = edits
        let startedStored = storedEdits
        let askedAt = ContinuousClock.now
        do {
            let fresh = try await fetch()
            guard context.signIn.isCurrent else { return }
            status = .ok
            failure = nil
            guard !edits.editedSince(started) else { return }
            let now = context.now()
            value = fresh
            fetchedAt = now
            copy.askedAt = askedAt
            guard !storedEdits.editedSince(startedStored), !copy.storedWasAskedLater else { return }
            copy.save(fresh, fetchedAt: now, askedAt: askedAt)
        } catch {
            guard context.signIn.isCurrent else { return }
            status = .failed
            failure = error
            failureCount += 1
        }
    }
}

extension AssignmentAnswers {
    static func persistRound(
        _ assignments: [SDAssignment],
        records: [MoodleAssignmentRecord],
        closed: ClosedUnsubmittedAnswerTimes,
        answered: [Int: ContinuousClock.Instant],
        account: String,
        fetchedAt: Date,
        assignments store: AssignmentStore,
        moodle: MoodleFiles,
        rounds: AssignmentRounds = .shared,
        for signIn: SignIn
    ) -> Bool {
        guard !Task.isCancelled, store.saveAssignments(assignments, for: signIn) else { return false }
        MoodleCacheContext(account: account, cache: moodle, assignments: store, signIn: signIn)
            .save(records, fetchedAt: fetchedAt, name: MoodleAssignmentRecord.cacheName)
        store.replaceClosedUnsubmittedAssignments(closed, for: signIn)
        saveMoodleCalendarEvents(of: assignments, in: store, for: signIn)
        for (id, askedAt) in answered { rounds.statusAskedAt[String(id)] = askedAt }
        return true
    }
}
