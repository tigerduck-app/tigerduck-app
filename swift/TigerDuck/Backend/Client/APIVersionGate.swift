import Defaults
import Foundation

/// Latches for good once a TigerDuck backend response retires this app, and the app then asks
/// the user to update. Only backend responses are noted: a 410 from the school's servers means
/// a page moved.
///
/// The backend judges `app_version_retired` by the version stored at the device's last sign-in or
/// device register, so right after an update it can still judge the build before. Such an answer
/// latches only for a request sent after this build's version was stored; until then the gate
/// asks for a report, then asks again.
@MainActor
@Observable
final class APIVersionGate {
    static let shared = APIVersionGate()

    static let versionRetired = "app_version_retired"
    static let retiringCodes: Set<String> = ["api_retired", versionRetired]
    private static let reportInterval: Duration = .seconds(30)

    private(set) var isRetired = false
    @ObservationIgnored var reportVersion: (@MainActor () -> Void)?
    @ObservationIgnored var askAgain: (@MainActor () -> Void)?

    private let build: String?
    private let storeReported: (String) -> Void
    @ObservationIgnored private var reportedInEarlierLaunch: Bool
    @ObservationIgnored private var firstReportStoredAt: ContinuousClock.Instant?
    @ObservationIgnored private var reportAskedAt: ContinuousClock.Instant?
    @ObservationIgnored private var heldBack = false

    init(
        build: String? = APIVersionGate.thisBuild,
        reportedBuild: String? = Defaults[.versionReportedBuild],
        storeReported: @escaping (String) -> Void = { Defaults[.versionReportedBuild] = $0 }
    ) {
        self.build = build
        self.storeReported = storeReported
        reportedInEarlierLaunch = build != nil && reportedBuild == build
    }

    nonisolated static var thisBuild: String? {
        AppVersion.bundleShortVersion.map { "\($0)+\(AppVersion.bundleBuild ?? "")" }
    }

    func note(statusCode: Int, code: String? = nil, sentAt: ContinuousClock.Instant? = nil) {
        guard !isRetired, Self.retires(status: statusCode, code: code) else { return }
        if code == Self.versionRetired, !judgesThisBuild(sentAt) {
            heldBack = true
            askForReport()
            return
        }
        isRetired = true
    }

    func versionReportStored() {
        if firstReportStoredAt == nil { firstReportStoredAt = .now }
        if let build { storeReported(build) }
        if heldBack {
            heldBack = false
            askAgain?()
        }
    }

    nonisolated static func retires(status: Int, code: String?) -> Bool {
        guard status == 410 else { return false }
        guard let code else { return true }
        return retiringCodes.contains(code)
    }

    func resetForTesting() {
        isRetired = false
        reportAskedAt = nil
        heldBack = false
    }

    private func judgesThisBuild(_ sentAt: ContinuousClock.Instant?) -> Bool {
        if build == nil || reportedInEarlierLaunch { return true }
        guard let firstReportStoredAt, let sentAt else { return false }
        return sentAt >= firstReportStoredAt
    }

    private func askForReport() {
        let now = ContinuousClock.now
        if let reportAskedAt, now - reportAskedAt < Self.reportInterval { return }
        reportAskedAt = now
        reportVersion?()
    }
}
