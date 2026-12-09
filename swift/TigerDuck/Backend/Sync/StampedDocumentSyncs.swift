import Foundation

/// The syncs of the settings documents that are merged by the time beside each value, run together.
@MainActor
final class StampedDocumentSyncs {
    typealias FinishedRuns = (clubs: Int, penPals: Int)

    let clubs: ClubSubscriptionsSyncer
    let penPals: StampedDocumentSyncer<PenPalPreferences>

    init(authTokenManager: AuthTokenManager) {
        clubs = ClubSubscriptionsSyncer(authTokenManager: authTokenManager)
        penPals = StampedDocumentSyncer(store: .shared, authTokenManager: authTokenManager)
    }

    /// Hands each document's changes on this device to its sync.
    func watchEdits() {
        ClubSubscriptions.shared.onChange = { [weak self] in
            Task { await self?.clubs.sync() }
        }
        ImportedClassTableStore.shared.onEdit = { PenPalPreferences.shared.recordList(for: $0) }
        PenPalPreferences.shared.onChange = { [weak self] in
            Task { await self?.penPals.sync() }
        }
    }

    /// The runs each sync has finished, which tell a snapshot fetched before a run from one after.
    var finishedRuns: FinishedRuns { (clubs.finishedRuns, penPals.finishedRuns) }

    func sync() async -> FullSyncOutcome {
        let clubsOutcome = await clubs.sync()
        return await penPals.sync().after(clubsOutcome)
    }

    /// `json` is the snapshot a full sync for `signIn` fetched when the syncs had finished `runs`.
    func sync(snapshot json: [String: Any], runsBeforeSnapshot runs: FinishedRuns, for signIn: SignIn) async -> FullSyncOutcome {
        let clubsOutcome = await clubs.sync(
            snapshot: SettingsDocument.inSnapshot(json, namespace: ClubSubscriptionsDocument.namespace),
            runsBeforeSnapshot: runs.clubs, for: signIn
        )
        return await penPals.sync(
            snapshot: SettingsDocument.inSnapshot(json, namespace: PenPalsDocument.namespace),
            runsBeforeSnapshot: runs.penPals, for: signIn
        ).after(clubsOutcome)
    }

    func retryUnacknowledged() {
        clubs.retryUnacknowledged()
        penPals.retryUnacknowledged()
    }
}
