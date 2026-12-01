import Defaults
import Foundation
import MetricKit
import os

/// Sends MetricKit's crash reports to `POST /v4/crashes` with the session, or to
/// `/v4/crashes/anonymous` with the device's secret while signed out. Reports wait in Defaults until
/// the backend takes or refuses them, and none is sent before onboarding is done. They go with the
/// sign-in of the launch, and after an account switch wait for the launch after it; each names the
/// account of the launch that crashed, which the backend keeps only for that account's session.
@MainActor
enum CrashReportUploads {
    /// One upload's worth; past it the oldest are dropped.
    static let kept = 20

    private struct Uploader {
        let api: PushAPIClient
        let tokens: AuthTokenManager
        let identity: PushIdentity
        let signIn: SignIn
        let isOnboarded: @MainActor () -> Bool
    }

    private struct Upload: Encodable {
        let reports: [CrashReport]
    }

    private struct AnonymousUpload: Encodable {
        let device_id: String
        let device_secret: String
        let reports: [CrashReport]
    }

    private static var uploader: Uploader?
    private static var subscriber: CrashSubscriber?
    private static var isSending = false

    static func start(
        api: PushAPIClient, tokens: AuthTokenManager, identity: PushIdentity, signIn: SignIn,
        isOnboarded: @escaping @MainActor () -> Bool
    ) {
        guard subscriber == nil else { return }
        uploader = Uploader(api: api, tokens: tokens, identity: identity, signIn: signIn, isOnboarded: isOnboarded)
        let subscriber = CrashSubscriber(platform: PushDeviceClass.platform(for: PushDeviceClass.resolvedForBuild)) { reports in
            Task { @MainActor in await receive(reports) }
        }
        MXMetricManager.shared.add(subscriber)
        self.subscriber = subscriber
        Task {
            LaunchAccounts.note(accessToken: await tokens.storedAccessToken)
            await send()
        }
    }

    static func receive(_ reports: [CrashReport]) async {
        Defaults[.pendingCrashReports] = Self.keeping(Defaults[.pendingCrashReports], adding: reports)
        await send()
    }

    nonisolated static func keeping(_ pending: [CrashReport], adding reports: [CrashReport]) -> [CrashReport] {
        let known = Set(pending.map(\.client_report_id))
        return Array((pending + reports.filter { !known.contains($0.client_report_id) }).suffix(kept))
    }

    /// Only a body the backend cannot read is refused for good. A device that has not bound its
    /// secret yet (403), lost its row (404) or has no device (400) can still send later.
    nonisolated static func dropsAfter(_ error: Error) -> Bool {
        guard case PushAPIError.httpStatus(let status, _, _) = error else { return false }
        return status == 413 || status == 422
    }

    /// Reports that arrive during an upload go in the next one.
    static func send() async {
        guard let uploader, uploader.isOnboarded(), !isSending else { return }
        isSending = true
        defer { isSending = false }
        var tried: Set<String> = []
        while true {
            let pending = Defaults[.pendingCrashReports]
            guard pending.contains(where: { !tried.contains($0.client_report_id) }) else { return }
            tried.formUnion(pending.map(\.client_report_id))
            await upload(pending, by: uploader)
        }
    }

    private static func upload(_ pending: [CrashReport], by uploader: Uploader) async {
        do {
            if await uploader.tokens.isLoggedIn {
                let request = try BackendRequest("POST", "crashes").json(Upload(reports: pending))
                _ = try await uploader.api.backend.send(request.sent(for: uploader.signIn))
            } else {
                guard let secret = uploader.identity.secret else { return }
                let anonymous = pending.map { report in
                    var report = report
                    report.user_id = nil
                    return report
                }
                let body = AnonymousUpload(device_id: try uploader.identity.storedUUID(), device_secret: secret, reports: anonymous)
                var request = try BackendRequest("POST", "crashes", "anonymous").json(body)
                request.authenticated = false
                _ = try await uploader.api.backend.send(request)
            }
            forget(pending)
        } catch {
            AppLogger.network.info("crash reports not sent: \(error, privacy: .private)")
            if dropsAfter(error) { forget(pending) }
        }
    }

    /// After a switch to another backend, nothing kept for the old one goes to the new one.
    static func forgetBackend() {
        Defaults[.pendingCrashReports] = []
        LaunchAccounts.forget()
    }

    private static func forget(_ sent: [CrashReport]) {
        let ids = Set(sent.map(\.client_report_id))
        Defaults[.pendingCrashReports] = Defaults[.pendingCrashReports].filter { !ids.contains($0.client_report_id) }
    }
}
