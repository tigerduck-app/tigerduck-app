import Foundation

/// One stamped document's sync, whatever its store.
@MainActor
protocol StampedDocumentSyncing: AnyObject {
    var finishedRuns: Int { get }
    func sync() async -> FullSyncOutcome
    func sync(inSnapshot json: [String: Any], runsBeforeSnapshot: Int, for signIn: SignIn) async -> FullSyncOutcome
    func retryUnacknowledged()
}

extension StampedDocumentSyncer: StampedDocumentSyncing {
    func sync(inSnapshot json: [String: Any], runsBeforeSnapshot: Int, for signIn: SignIn) async -> FullSyncOutcome {
        await sync(
            snapshot: SettingsDocument.inSnapshot(json, namespace: Store.Document.namespace),
            runsBeforeSnapshot: runsBeforeSnapshot, for: signIn
        )
    }
}

/// The syncs of the settings documents that are merged by the time beside each value, run together.
@MainActor
final class StampedDocumentSyncs {
    private let clubs: ClubSubscriptionsSyncer
    private let penPals: StampedDocumentSyncer<PenPalPreferences>
    private let scheduleDisplay: StampedDocumentSyncer<StampedDocumentBox<ScheduleDisplayDocument>>
    /// The Mac has no home page and its own tabs, so it neither reads nor writes `home_layout`.
    #if os(iOS)
    private let homeLayout: StampedDocumentSyncer<StampedDocumentBox<HomeLayoutDocument>>
    private var all: [any StampedDocumentSyncing] { [clubs, penPals, scheduleDisplay, homeLayout] }
    #else
    private var all: [any StampedDocumentSyncing] { [clubs, penPals, scheduleDisplay] }
    #endif

    init(authTokenManager: AuthTokenManager) {
        clubs = ClubSubscriptionsSyncer(authTokenManager: authTokenManager)
        penPals = StampedDocumentSyncer(store: .shared, authTokenManager: authTokenManager)
        scheduleDisplay = StampedDocumentSyncer(store: ScheduleDisplay.shared.box, authTokenManager: authTokenManager)
        #if os(iOS)
        homeLayout = StampedDocumentSyncer(store: HomeArrangement.shared.box, authTokenManager: authTokenManager)
        #endif
    }

    func watchEdits() {
        ClubSubscriptions.shared.onChange = { [weak self] in
            Task { await self?.clubs.sync() }
        }
        ImportedClassTableStore.shared.onEdit = { PenPalPreferences.shared.recordList(for: $0) }
        PenPalPreferences.shared.onChange = { [weak self] in
            Task { await self?.penPals.sync() }
        }
        ScheduleDisplay.shared.box.onChange = { [weak self] in
            Task { await self?.scheduleDisplay.sync() }
        }
        #if os(iOS)
        HomeArrangement.shared.box.onChange = { [weak self] in
            Task { await self?.homeLayout.sync() }
        }
        #endif
    }

    /// The runs each sync has finished, which tell a snapshot fetched before a run from one after.
    var finishedRuns: [Int] { all.map(\.finishedRuns) }

    func sync() async -> FullSyncOutcome {
        var outcome = FullSyncOutcome.skipped
        for (index, syncer) in all.enumerated() {
            let next = await syncer.sync()
            outcome = index == 0 ? next : next.after(outcome)
        }
        return outcome
    }

    /// `json` is the snapshot a full sync for `signIn` fetched when the syncs had finished `runs`.
    func sync(snapshot json: [String: Any], runsBeforeSnapshot runs: [Int], for signIn: SignIn) async -> FullSyncOutcome {
        var outcome = FullSyncOutcome.skipped
        for (index, syncer) in all.enumerated() {
            let next = await syncer.sync(inSnapshot: json, runsBeforeSnapshot: runs[index], for: signIn)
            outcome = index == 0 ? next : next.after(outcome)
        }
        return outcome
    }

    func retryUnacknowledged() {
        for syncer in all { syncer.retryUnacknowledged() }
    }
}
