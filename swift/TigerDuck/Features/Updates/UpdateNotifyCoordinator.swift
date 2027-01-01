import Foundation
import Defaults
import os
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// On the Mac the lookup answers with the universal purchase's one record and no Mac version.
/// The Mac ships the same marketing version from the same target, so that version stands in,
/// and Update Now opens the Mac App Store page. What's New is iPhone-only; the Mac shows an
/// alert (`MacUpdateCheck.swift`). The 7-day same-version "Later" cooldown mirrors Android's
/// `UpdatePromptGate.COOLDOWN_MS`, and the What's New flow matches Android's, keyed by versionCode.
@MainActor
@Observable
final class UpdateNotifyCoordinator {
    var pendingUpdate: PendingUpdate?

    var pendingWhatsNew: WhatsNewPresentation?

    var isCheckingForUpdate = false

    var lastManualCheckResult: ManualCheckResult?

    private enum Finding {
        case newer(PendingUpdate)
        case upToDate
        case unreadable
        case failed
    }

    typealias ErrorReporter = AppStoreLookup.ErrorReporter

    private let appStore: AppStoreLookup
    private let testFlight: TestFlightLookup
    private let repository: WhatsNewRepository

    nonisolated init(
        bundleId: String = Bundle.main.bundleIdentifier ?? "org.ntust.app.TigerDuck",
        session: URLSession = .shared,
        testFlight: TestFlightLookup = TestFlightLookup(),
        repository: WhatsNewRepository? = nil,
        reportError: @escaping ErrorReporter = { AppLogger.captureError($0, context: $1) }
    ) {
        appStore = AppStoreLookup(bundleId: bundleId, session: session, reportError: reportError)
        self.testFlight = testFlight
        self.repository = repository ?? WhatsNewRepository()
    }

    func hasWhatsNewContent(in app: AppEnvironment) -> Bool {
        latestWhatsNew(in: app) != nil
    }

    func latestWhatsNew(in app: AppEnvironment) -> WhatsNewPresentation? {
        let languageTag = WhatsNewLanguage.currentLanguageTag
        let current = AppVersion.current
        return WhatsNewFlowBuilder.replay(
            language: WhatsNewLanguage(languageTag: languageTag),
            upTo: current,
            releases: WhatsNewCatalog.releases,
            latestSummary: repository.latestEntry(languageTag: languageTag, upTo: current),
            summaryFor: { repository.entry(forVersion: $0, languageTag: languageTag) },
            isApplicable: { $0.isApplicable(app) }
        )
    }

    func evaluateWhatsNewOnLaunch(in app: AppEnvironment) {
        let lastShown = Defaults[.lastShownWhatsNewVersion].flatMap(AppVersion.init)
        let current = AppVersion.current
        if let lastShown, !(lastShown < current) { return }

        let version = bundleVersionString
        let languageTag = WhatsNewLanguage.currentLanguageTag
        Defaults[.lastShownWhatsNewVersion] = version
        pendingWhatsNew = WhatsNewFlowBuilder.upgrade(
            from: lastShown,
            to: current,
            version: version,
            language: WhatsNewLanguage(languageTag: languageTag),
            releases: WhatsNewCatalog.releases,
            summaries: repository.entries(languageTag: languageTag),
            isApplicable: { $0.isApplicable(app) }
        )
    }

    func acknowledgeWhatsNew() {
        Defaults[.lastShownWhatsNewVersion] = bundleVersionString
        pendingWhatsNew = nil
    }

    nonisolated func seedWhatsNewOnFreshInstall() {
        Defaults[.lastShownWhatsNewVersion] = Self.bundleVersionString
    }

    func checkInBackground() {
        #if os(iOS)
        guard Defaults[.hasCompletedOnboarding] else { return }
        #endif
        #if DEBUG
        if DebugSimulatedUpdate.consume() {
            Task { await surfaceSyntheticUpdatePrompt() }
            return
        }
        #endif
        let last = Defaults[.lastUpdateCheckAt]
        if let last {
            let delta = Date().timeIntervalSince(last)
            if delta >= 0 && delta < AppConstants.updateCheckThrottle {
                return
            }
        }
        Task { await performCheck(manual: false, isFirst: last == nil) }
    }

    #if DEBUG
    private func surfaceSyntheticUpdatePrompt() async {
        let appStoreURL = await appStore.anyStoreLink() ?? URL(string: "https://apps.apple.com/")!
        pendingUpdate = PendingUpdate(latestVersion: "99.0.0", url: appStoreURL, source: .appStore)
    }
    #endif

    func checkManually() async {
        await performCheck(manual: true)
    }

    func handleUpdatePromptAction(_ action: UpdatePromptAction) {
        guard let pending = pendingUpdate else { return }
        switch action {
        case .updateNow:
            #if os(iOS)
            UIApplication.shared.open(pending.url, options: [:], completionHandler: nil)
            #else
            NSWorkspace.shared.open(pending.url)
            #endif
            pendingUpdate = nil
        case .later:
            Defaults[.lastPromptedUpdateVersion] = pending.latestVersion
            Defaults[.lastPromptedUpdateAt] = Date()
            pendingUpdate = nil
        case .skipThisVersion:
            Defaults[.skippedUpdateVersion] = pending.latestVersion
            pendingUpdate = nil
        }
    }

    enum UpdatePromptAction {
        case updateNow
        case later
        case skipThisVersion
    }

    #if os(iOS)

    /// Single sheet item consumed by ``updateNotifySheetHost()``. Both
    /// pending flags fold into the same `.sheet(item:)` to avoid the
    /// SwiftUI race that stacking two `.sheet(item:)` modifiers on the
    /// same view introduces. What's New presents first when both are
    /// set so the upgrade summary is read before the next-version
    /// prompt — dismissing it lets the update prompt take its place on
    /// the next observation cycle.
    var activeNotifySheet: NotifySheet? {
        if let entry = pendingWhatsNew { return .whatsNew(entry) }
        if let pending = pendingUpdate { return .update(pending) }
        return nil
    }

    func dismissActiveNotifySheet() {
        if pendingWhatsNew != nil {
            acknowledgeWhatsNew()
            return
        }
        if pendingUpdate != nil {
            pendingUpdate = nil
        }
    }
    #endif

    private func performCheck(manual: Bool, isFirst: Bool = false) async {
        if manual {
            isCheckingForUpdate = true
            lastManualCheckResult = nil
        }
        defer { if manual { isCheckingForUpdate = false } }

        let source: UpdateSource = await testFlight.isInstalledFromTestFlight() ? .testFlight : .appStore
        if source == .testFlight, isFirst {
            // App Review runs in the sandbox too, on a new install, and has no TestFlight to go to.
            Defaults[.lastUpdateCheckAt] = Date()
            return
        }
        let finding = await source == .testFlight ? checkTestFlight() : checkAppStore()
        if case .failed = finding, !manual { return }
        Defaults[.lastUpdateCheckAt] = Date()

        switch finding {
        case .failed, .unreadable:
            if manual { lastManualCheckResult = .failed(source) }
        case .upToDate:
            if manual { lastManualCheckResult = .upToDate }
        case .newer(let pending):
            guard manual || !isHeldBack(pending.latestVersion) else { return }
            pendingUpdate = pending
            if manual { lastManualCheckResult = .offered(pending) }
        }
    }

    private func checkTestFlight() async -> Finding {
        do {
            guard let build = try await testFlight.newerBuild() else { return .upToDate }
            return .newer(PendingUpdate(
                latestVersion: "\(build.version) (\(build.build))", url: TestFlightLookup.appPage, source: .testFlight
            ))
        } catch {
            AppLogger.network.info("TestFlight builds fetch failed: \(error, privacy: .private)")
            return .failed
        }
    }

    private func checkAppStore() async -> Finding {
        switch await appStore.latest() {
        case .failed:
            return .failed
        case .noRecord:
            // Apple has no public record (an unlisted region), so nothing newer is public.
            return .upToDate
        case .found(let lookup):
            guard let latest = AppVersion(lookup.version) else {
                appStore.reportUnparseableVersion(lookup.version)
                return .unreadable
            }
            guard latest > AppVersion.current else { return .upToDate }
            return .newer(PendingUpdate(
                latestVersion: lookup.version, url: AppStoreLookup.storeLink(trackId: lookup.trackId), source: .appStore
            ))
        }
    }

    private func isHeldBack(_ version: String) -> Bool {
        if Defaults[.skippedUpdateVersion] == version { return true }
        guard Defaults[.lastPromptedUpdateVersion] == version, let lastPromptedAt = Defaults[.lastPromptedUpdateAt] else {
            return false
        }
        return (0..<AppConstants.updatePromptCooldown).contains(Date().timeIntervalSince(lastPromptedAt))
    }

    nonisolated static var bundleVersionString: String {
        if let raw = AppVersion.bundleShortVersion {
            return raw
        }
        assertionFailure("CFBundleShortVersionString missing from Bundle.main — What's New gate will use the 0.0.0 fallback.")
        return "0.0.0"
    }

    private var bundleVersionString: String { Self.bundleVersionString }
}
