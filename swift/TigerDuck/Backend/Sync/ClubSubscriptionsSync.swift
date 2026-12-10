import Foundation

nonisolated enum ClubSubscriptionsSync {
    static let namespace = ClubSubscriptionsDocument.namespace

    typealias SyncError = StampedDocumentSync.SyncError

    static func sync(
        local: ClubSubscriptionsDocument,
        client: SettingsDocumentClient,
        stored: SettingsDocument?,
        now: Date = Date(),
        mayWrite: () -> Bool
    ) async throws -> ClubSubscriptionsDocument? {
        try await StampedDocumentSync.sync(local: local, client: client, stored: stored, now: now, mayWrite: mayWrite)
    }
}
