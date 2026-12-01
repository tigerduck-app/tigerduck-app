import Foundation
import os

/// Whether this device applied a sync answer it read, which the portal's Student page lists
/// (`POST /v4/sync/applied`). Nothing waits on it, and a refused report is dropped.
@MainActor
enum SyncApplyReport {
    static func applied(via client: PushAPIClient, for signIn: SignIn) {
        send(failure: nil, via: client, for: signIn)
    }

    static func failed(_ code: String, via client: PushAPIClient, for signIn: SignIn) {
        send(failure: code, via: client, for: signIn)
    }

    /// Why an answer was not applied; nil for a failure before one was read, such as no network.
    nonisolated static func code(of error: Error, afterRead: Bool) -> String? {
        if case PushAPIError.decodingFailed = error { return "decode" }
        return afterRead ? "apply" : nil
    }

    private static func send(failure code: String?, via client: PushAPIClient, for signIn: SignIn) {
        Task {
            do {
                try await client.reportSyncApplied(failure: code, for: signIn)
            } catch {
                AppLogger.sync.info("[sync] apply report not sent: \(error, privacy: .private)")
            }
        }
    }
}
