import Defaults
import Foundation
import os

/// Once our own backend retires this app or names a minimum version above it, the app shows only the
/// update it needs and sends only `GET app-home`, whose next answer can take a minimum back. A user's
/// own backend, which a blocked app could not leave, and a 410 without a code only ask for it.
///
/// The backend judges `app_version_retired` by the version stored at the device's last sign-in or
/// device register, so right after an update it can still judge the build before. Such an answer
/// latches only for a request sent after this build's version was stored; until then the gate
/// asks for a report, then asks again.
@MainActor
@Observable
final class APIVersionGate {
    static let shared = APIVersionGate(onChange: { blocksApp in sharedBlock.withLock { $0 = blocksApp } })
    private nonisolated static let sharedBlock = OSAllocatedUnfairLock(initialState: false)

    nonisolated static var blocksRequests: Bool { sharedBlock.withLock { $0 } }

    static let versionRetired = "app_version_retired"
    static let retiringCodes: Set<String> = ["api_retired", versionRetired]
    private static let reportInterval: Duration = .seconds(30)

    var isRetired: Bool { !reasons.isEmpty }
    var blocksApp: Bool { !reasons.isDisjoint(with: [.refused, .belowMinimum]) }
    private var reasons: Set<Reason> = [] { didSet { onChange(blocksApp) } }
    @ObservationIgnored var reportVersion: (@MainActor () -> Void)?
    @ObservationIgnored var askAgain: (@MainActor () -> Void)?

    private let build: String?
    private let storeReported: (String) -> Void
    private let backendInUse: () -> URL
    private let onChange: (_ blocksApp: Bool) -> Void
    @ObservationIgnored private var reportedInEarlierLaunch: Bool
    @ObservationIgnored private var report = Report()

    private enum Reason { case refused, belowMinimum, unconfirmed }

    private struct Report {
        var firstStoredAt: ContinuousClock.Instant?
        var askedAt: ContinuousClock.Instant?
        var heldBack = false
    }

    init(
        build: String? = AppVersion.bundleVersionAndBuild,
        reportedBuild: String? = Defaults[.versionReportedBuild],
        storeReported: @escaping (String) -> Void = { Defaults[.versionReportedBuild] = $0 },
        backendInUse: @escaping () -> URL = PushServerConfig.serverURLInUse,
        onChange: @escaping (_ blocksApp: Bool) -> Void = { _ in }
    ) {
        self.build = build
        self.storeReported = storeReported
        self.backendInUse = backendInUse
        self.onChange = onChange
        reportedInEarlierLaunch = build != nil && reportedBuild == build
    }

    func connect(to push: PushCoordinator, signIn: @escaping @MainActor () -> SignIn) {
        reportVersion = { Task { await DeviceRegistration.reportVersion(on: push.registration) } }
        askAgain = { Task { _ = try? await push.fetchRevision(for: signIn()) } }
    }

    nonisolated static func isOurs(_ backend: URL?) -> Bool {
        backend?.host().map(TLSPinMatcher.hostName) == AppConstants.productionPushServerURL.host()
    }

    func note(statusCode: Int, code: String? = nil, sentAt: ContinuousClock.Instant? = nil, from backend: URL? = nil) {
        guard !reasons.contains(.refused), Self.retires(status: statusCode, code: code) else { return }
        if code == Self.versionRetired, !judgesThisBuild(sentAt) {
            report.heldBack = true
            askForReport()
            return
        }
        guard let code, Self.isOurs(backend), Self.isOurs(backendInUse()) else {
            reasons.insert(.unconfirmed)
            return
        }
        reasons.insert(code == Self.versionRetired ? .belowMinimum : .refused)
    }

    func note(_ minimums: AppHomeAnswer.MinimumVersions?, from backend: URL, version: AppVersion = .current) {
        guard let minimums else { return }
        if let minimum = minimums.apple.flatMap(AppVersion.init), version < minimum {
            reasons.insert(Self.isOurs(backend) ? .belowMinimum : .unconfirmed)
        } else {
            reasons.remove(.belowMinimum)
        }
    }

    func versionReportStored() {
        if report.firstStoredAt == nil { report.firstStoredAt = .now }
        if let build { storeReported(build) }
        if report.heldBack {
            report.heldBack = false
            askAgain?()
        }
    }

    nonisolated static func retires(status: Int, code: String?) -> Bool {
        guard status == 410 else { return false }
        guard let code else { return true }
        return retiringCodes.contains(code)
    }

    private func judgesThisBuild(_ sentAt: ContinuousClock.Instant?) -> Bool {
        if build == nil || reportedInEarlierLaunch { return true }
        guard let firstStoredAt = report.firstStoredAt, let sentAt else { return false }
        return sentAt >= firstStoredAt
    }

    private func askForReport() {
        let now = ContinuousClock.now
        if let askedAt = report.askedAt, now - askedAt < Self.reportInterval { return }
        report.askedAt = now
        reportVersion?()
    }
}
