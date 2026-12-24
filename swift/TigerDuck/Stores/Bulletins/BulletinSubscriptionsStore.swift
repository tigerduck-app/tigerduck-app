import Foundation
import Observation
import os

@MainActor
@Observable
final class BulletinSubscriptionsStore {
    enum LoadState: Sendable, Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    enum SaveState: Sendable, Equatable {
        case idle
        case saving
        case saved
        case failed(String)
    }

    var pending: [BulletinAPI.SubscriptionRule] = []
    private(set) var loadState: LoadState = .idle
    private(set) var saveState: SaveState = .idle
    private(set) var isDirty: Bool = false

    private var apiClient: BulletinAPIClient
    @ObservationIgnored private var signIn: SignIn?
    @ObservationIgnored private let saves = CoalescedRuns()
    private let retryDelay: @Sendable (Duration) async -> Void
    private let logger = Logger(subsystem: "org.ntust.app.TigerDuck", category: "Bulletin.Subs")

    init(
        apiClient: BulletinAPIClient? = nil,
        retryDelay: @escaping @Sendable (Duration) async -> Void = { try? await AppClock.sleep(until: ContinuousClock.now + $0) }
    ) {
        self.apiClient = apiClient ?? BulletinAPIClient()
        self.retryDelay = retryDelay
    }

    func configure(authTokenManager: AuthTokenManager, for signIn: SignIn) {
        configure(for: signIn) { BulletinAPIClient(backend: BackendClient(auth: authTokenManager.backendAuth), for: $0) }
    }

    /// Binds the store to `signIn` unless the sign-in it holds is still current. Leaving an ended one
    /// drops that account's rules, so neither its edits nor a reply still on the way reach the next account.
    func configure(for signIn: SignIn, client makeClient: (SignIn) -> BulletinAPIClient) {
        guard self.signIn?.isCurrent != true else { return }
        if self.signIn != nil {
            (pending, isDirty, loadState, saveState) = ([], false, .idle, .idle)
            saves.dropQueuedRun()
        }
        self.signIn = signIn
        apiClient = makeClient(signIn)
    }

    func load() async {
        if case .loading = loadState { return }
        if isDirty {
            logger.info("subscriptions load skipped (dirty): pendingCount=\(self.pending.count, privacy: .public)")
            return
        }
        loadState = .loading
        let before = pending
        let client = apiClient
        do {
            let response = try await client.getSubscriptions()
            guard client === apiClient else { return }
            if pending == before {
                pending = response.items
                isDirty = false
            }
            loadState = .loaded
            logger.info("subscriptions loaded count=\(response.items.count, privacy: .public)")
        } catch {
            guard client === apiClient else { return }
            logger.error("subscription load failed: \(error.localizedDescription, privacy: .private)")
            loadState = .failed(error.localizedDescription)
        }
    }

    func save() async {
        await saves.run { await self.saveOnce() }
    }

    private func saveOnce() async {
        saveState = .saving
        let sent = pending
        let client = apiClient
        logger.info("subscription save starting ruleCount=\(sent.count, privacy: .public)")
        let maxAttempts = 4
        for attempt in 1...maxAttempts {
            do {
                let response = try await client.putSubscriptions(rules: sent)
                guard client === apiClient else { return }
                guard pending == sent else {
                    logger.info("subscription save landed under a newer edit; saving that next")
                    saves.runAgain()
                    return
                }
                pending = response.items
                isDirty = false
                saveState = .saved
                logger.info("subscription save success serverCount=\(response.items.count, privacy: .public)")
                return
            } catch BulletinAPIError.httpStatus(let code, _) where code == 404 {
                if attempt == maxAttempts {
                    break
                }
                let delayMs = 250 * (1 << (attempt - 1))
                logger.info("PUT subscriptions 404 (attempt \(attempt, privacy: .public)); retrying in \(delayMs, privacy: .public)ms")
                await retryDelay(.milliseconds(delayMs))
                if Task.isCancelled || client !== apiClient { return }
            } catch {
                logger.error("subscription save failed: \(error.localizedDescription, privacy: .private)")
                if client === apiClient, pending == sent { saveState = .failed(error.localizedDescription) }
                return
            }
        }
        logger.error("subscription save gave up after \(maxAttempts, privacy: .public) 404 attempts")
        if client === apiClient, pending == sent {
            saveState = .failed(String(localized: "bulletin_subscription_device_not_registered"))
        }
    }

    func makeNewRule() -> BulletinAPI.SubscriptionRule {
        BulletinAPI.SubscriptionRule(
            name: nil,
            orgs: [],
            tags: [],
            mode: .and,
            enabled: true
        )
    }

    func upsert(_ rule: BulletinAPI.SubscriptionRule) {
        if let index = pending.firstIndex(where: { $0.clientId == rule.clientId }) {
            if pending[index] != rule {
                pending[index] = rule
                isDirty = true
                logger.info("upsert updated clientId=\(rule.clientId.uuidString, privacy: .public)")
            }
        } else {
            pending.append(rule)
            isDirty = true
            logger.info("upsert appended clientId=\(rule.clientId.uuidString, privacy: .public) pendingCount=\(self.pending.count, privacy: .public)")
        }
        saveState = .idle
    }

    func removeRule(clientId: UUID) {
        let before = pending.count
        pending.removeAll { $0.clientId == clientId }
        if pending.count != before { isDirty = true }
        saveState = .idle
    }

    func clearSaveState() {
        if case .failed = saveState {
            saveState = .idle
        } else if case .saved = saveState {
            saveState = .idle
        }
    }

    func seedDefault(from taxonomy: BulletinAPI.TaxonomyResponse) {
        guard pending.isEmpty else { return }
        pending.append(
            BulletinAPI.SubscriptionRule(
                name: String(localized: "bulletin_subscription_default_seed_name"),
                orgs: [],
                tags: taxonomy.defaultTags,
                mode: .and,
                enabled: true
            )
        )
        isDirty = true
        saveState = .idle
    }
}

/// Runs one job at a time. A run asked for while one is going makes it go once more, and the
/// caller returns when that run has finished.
@MainActor
private final class CoalescedRuns {
    private var running: Task<Void, Never>?
    private var askedAgain = false

    func run(_ job: @escaping @MainActor () async -> Void) async {
        askedAgain = true
        if let running {
            await running.value
            return
        }
        let task = Task {
            while askedAgain {
                askedAgain = false
                await job()
            }
        }
        running = task
        await task.value
        running = nil
    }

    func runAgain() {
        askedAgain = true
    }

    func dropQueuedRun() {
        askedAgain = false
    }
}
