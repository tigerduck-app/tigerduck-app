import Foundation
import os

/// Whether this device applied a sync answer it read, which the portal's Student page lists
/// (`POST /v4/sync/applied`). Nothing waits on it, and a refused report is dropped.
@MainActor
enum SyncApplyReport {
    /// The backend keeps every report and takes 30 from a device an hour.
    nonisolated static let repeatAfter: TimeInterval = 10 * 60

    nonisolated struct Sent: Equatable {
        let code: String?
        let at: Date
    }

    private static var lastSent = SignInBound<Sent?>(empty: nil)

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

    /// The same result within `repeatAfter` of the last one sent.
    nonisolated static func repeats(_ last: Sent?, code: String?, at now: Date) -> Bool {
        guard let last, last.code == code else { return false }
        return now.timeIntervalSince(last.at) < repeatAfter
    }

    private static func send(failure code: String?, via client: PushAPIClient, for signIn: SignIn) {
        let now = AppClock.now()
        guard !repeats(lastSent.value, code: code, at: now) else { return }
        lastSent.set(Sent(code: code, at: now), for: signIn)
        Task {
            let endBackgroundTask = await AppBackgroundTask.begin(named: "Sync apply report")
            do {
                try await client.reportSyncApplied(failure: code, for: signIn)
            } catch {
                AppLogger.sync.info("[sync] apply report not sent: \(error, privacy: .private)")
            }
            await endBackgroundTask()
        }
    }
}
