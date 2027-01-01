import Foundation

@MainActor
final class CacheList {
    static let shared = CacheList()
    static let dailyLimit = 20

    struct Conditions {
        var isAllowed: @MainActor (SignIn) async -> Bool
        var savesData: @MainActor () -> Bool = {
            NetworkMonitor.shared.isConstrained || ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        var waitForIdle: @Sendable () async -> Void = { await MoodleTraffic.shared.waitUntilIdle(for: .seconds(10)) }
    }

    private static let rollout = SharedAnswers<SignIn, Bool>()

    private let conditions: Conditions
    private var running: Task<Void, Never>?

    init(conditions: Conditions? = nil) {
        self.conditions = conditions ?? Conditions(isAllowed: { signIn in
            let answer = try? await Self.rollout.answer(for: signIn, under: FreshnessPolicy(lifetime: 30 * 60)) {
                try await FeatureFlag.backgroundCache.isOn(for: signIn)
            }
            return answer == true
        })
    }

    func start(_ entries: [CacheListEntry], in context: MoodleCacheContext) {
        running?.cancel()
        running = Task { await run(entries, in: context) }
    }

    func stop() {
        running?.cancel()
        running = nil
    }

    func run(_ entries: [CacheListEntry], in context: MoodleCacheContext) async {
        guard await mayRun(in: context) else { return }
        var log = currentLog(following: entries, in: context)
        for entry in entries {
            for copy in entry.copies {
                await Task.yield()
                guard isDue(copy, of: entry, in: log, now: context.now()) else { continue }
                guard await mayLoad(log, in: context) else { return }
                log = currentLog(following: entries, in: context)
                guard isDue(copy, of: entry, in: log, now: context.now()) else { continue }
                let outcome = await Self.outcome(of: copy)
                guard outcome != .notAsked else { return }
                log = currentLog(following: entries, in: context)
                log.tried(copy.id, of: entry.name, at: context.now())
                save(log, in: context)
                guard outcome != .failed, !Task.isCancelled, context.signIn.isCurrent else { return }
            }
        }
    }

    private func currentLog(following entries: [CacheListEntry], in context: MoodleCacheContext) -> CacheListLog {
        let stored = context.cache.loadMoodleData(CacheListLog.self, name: CacheListLog.cacheName, account: context.account)?.value
            ?? CacheListLog()
        var log = stored
        for entry in entries { log.follow(version: entry.version, of: entry.name, now: context.now()) }
        if log != stored { save(log, in: context) }
        return log
    }

    private func save(_ log: CacheListLog, in context: MoodleCacheContext) {
        context.save(log, fetchedAt: context.now(), name: CacheListLog.cacheName)
    }

    private func isDue(_ copy: CacheListEntry.Copy, of entry: CacheListEntry, in log: CacheListLog, now: Date) -> Bool {
        !copy.isKept() && log.isDue(copy.id, of: entry.name, fetchedAt: copy.fetchedAt(), lifetime: entry.lifetime, now: now)
    }

    private func mayRun(in context: MoodleCacheContext) async -> Bool {
        guard !conditions.savesData() else { return false }
        return await conditions.isAllowed(context.signIn)
    }

    private func mayLoad(_ log: CacheListLog, in context: MoodleCacheContext) async -> Bool {
        guard log.triesInLastDay(now: context.now()) < Self.dailyLimit, await mayRun(in: context) else { return false }
        await conditions.waitForIdle()
        return !Task.isCancelled && context.signIn.isCurrent && !conditions.savesData()
    }

    private enum Outcome {
        case loaded
        /// Moodle keeps this copy from the student; the next may load.
        case refused
        /// Moodle was asked and gave nothing usable, which can be this copy's fault or Moodle's.
        case failed
        /// No network, a pause after a 429, an ended sign-in or a round that ended.
        case notAsked
    }

    private static func outcome(of copy: CacheListEntry.Copy) async -> Outcome {
        do {
            try await copy.load()
            return .loaded
        } catch {
            switch error as? MoodleWebserviceError {
            case .accessDenied: return .refused
            case .transientNetwork(_, .notConnectedToInternet?, _), .transientNetwork(_, .cancelled?, _),
                 .transientNetwork(_, .resourceUnavailable?, _): return .notAsked
            case .malformedResponse, .httpStatus, .transientNetwork, .siteMaintenance, .invalidToken: return .failed
            default: return .notAsked
            }
        }
    }
}
