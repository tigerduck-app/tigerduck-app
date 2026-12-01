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
        Task { await send(failure: nil, via: client, for: signIn) }
    }

    static func failed(_ code: String, via client: PushAPIClient, for signIn: SignIn) {
        Task { await send(failure: code, via: client, for: signIn) }
    }

    /// Sends nothing for a failure before an answer was read, such as no network.
    static func failed(after error: Error, afterRead: Bool, via client: PushAPIClient, for signIn: SignIn) {
        guard let code = code(of: error, afterRead: afterRead) else { return }
        failed(code, via: client, for: signIn)
    }

    /// A full answer counts as applied once its settings are: a failed club subscriptions sync, or
    /// notification settings still owed, reports `settings`. iOS may suspend the app once a silent
    /// push is answered, so a background task covers the wait and the report.
    static func afterSettings(
        clubs: Task<FullSyncOutcome, Never>, notifications: Task<Bool, Never>?, via client: PushAPIClient, for signIn: SignIn
    ) {
        Task {
            let endBackgroundTask = await AppBackgroundTask.begin(named: "Sync apply report")
            let clubsApplied = await clubs.value != .failed
            let notificationsApplied = await notifications?.value ?? true
            await send(failure: clubsApplied && notificationsApplied ? nil : "settings", via: client, for: signIn)
            await endBackgroundTask()
        }
    }

    /// Why an answer was not applied; nil for a failure before one was read and for a lost
    /// connection, which the next sync retries.
    nonisolated static func code(of error: Error, afterRead: Bool) -> String? {
        if case PushAPIError.decodingFailed = error { return "decode" }
        return afterRead && !(error is URLError) ? "apply" : nil
    }

    /// `code` nil reports the answer applied, else the reason it was not.
    nonisolated static func post(failure code: String?, via client: PushAPIClient, for signIn: SignIn) async throws {
        let body = PushAPI.SyncAppliedReport(result: code == nil ? "applied" : "failed", code: code)
        _ = try await client.backend.send(BackendRequest("POST", "sync", "applied").json(body).sent(for: signIn))
    }

    nonisolated static func repeats(_ last: Sent?, code: String?, at now: Date) -> Bool {
        guard let last, last.code == code else { return false }
        return now.timeIntervalSince(last.at) < repeatAfter
    }

    private static func send(failure code: String?, via client: PushAPIClient, for signIn: SignIn) async {
        let now = AppClock.now()
        guard !repeats(lastSent.value, code: code, at: now) else { return }
        lastSent.set(Sent(code: code, at: now), for: signIn)
        let endBackgroundTask = await AppBackgroundTask.begin(named: "Sync apply report")
        do {
            try await post(failure: code, via: client, for: signIn)
        } catch {
            AppLogger.sync.info("[sync] apply report not sent: \(error, privacy: .private)")
        }
        await endBackgroundTask()
    }
}
