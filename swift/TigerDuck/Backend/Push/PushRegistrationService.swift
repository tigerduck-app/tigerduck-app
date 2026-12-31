import Defaults
import Foundation
#if canImport(UIKit)
import UIKit
#endif
import os

struct PushRegistrationSnapshot: Sendable {
    let ptsTokenLength: Int
    let deviceTokenLength: Int
    let lastError: String?
    let lastAttemptFoundNoSession: Bool
    let lastRegisteredAt: Date?
}

/// Debug builds are issued sandbox tokens and TestFlight and App Store builds production ones.
nonisolated enum PushAPNsEnv {
    #if DEBUG
    static let resolvedForBuild = "development"
    #else
    static let resolvedForBuild = "production"
    #endif
}

nonisolated enum PushDeviceModel {
    static let current: String? = {
        #if os(macOS)
        return Sysctl.text(named: "hw.model")
        #else
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return simulated
        }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        #endif
    }()
}

nonisolated enum PushDeviceClass {
    @MainActor
    static var resolvedForBuild: String {
        #if os(macOS)
        return "mac"
        #else
        switch UIDevice.current.userInterfaceIdiom {
        case .pad:   return "ipad"
        case .mac:   return "mac"
        case .phone: return "iphone"
        default:     return "iphone"
        }
        #endif
    }

    static func platform(for deviceClass: String) -> String {
        switch deviceClass {
        case "ipad": return "ipados"
        case "mac":  return "macos"
        default:     return "ios"
        }
    }
}


actor PushRegistrationService {
    let requests: PushDeviceRequests
    var tokens = HeldTokens()
    var lastAttempt: Task<Void, Never>?
    var status = Status()
    #if os(iOS)
    var activities = ActivityRegistrations()
    #endif
    var retry = DeviceRetry()
    var running = RunningRegistrations()
    let debounceSleep: @Sendable (Duration) async -> Void
    let retrySleep: @Sendable (Duration) async -> Void
    private var chains = PatchChains()

    var logger: Logger { requests.logger }

    nonisolated var servesDemoAccount: Bool { requests.signIns.currentSignIn.isDemo }

    init(
        identity: PushIdentity,
        apiClient: PushAPIClient,
        signIns: SignInSeries,
        bundleId: String = "org.ntust.app.TigerDuck",
        attrsType: String = "TigerDuckActivityAttributes",
        apnsEnv: String = PushAPNsEnv.resolvedForBuild,
        deviceClass: String,
        debounceSleep: @escaping @Sendable (Duration) async -> Void = { try? await AppClock.sleep(until: ContinuousClock.now + $0) },
        retrySleep: @escaping @Sendable (Duration) async -> Void = { try? await AppClock.sleep(until: ContinuousClock.now + $0) }
    ) {
        self.requests = PushDeviceRequests(
            identity: identity, apiClient: apiClient, signIns: signIns, bundleId: bundleId,
            attrsType: attrsType, apnsEnv: apnsEnv, deviceClass: deviceClass
        )
        self.debounceSleep = debounceSleep
        self.retrySleep = retrySleep
    }

    static var renderedLanguageTag: String {
        Bundle.main.preferredLocalizations.first ?? "en"
    }

    func update(deviceToken: Data) async {
        let hex = deviceToken.hexEncodedString()
        guard hex != tokens.device else { return }
        tokens.device = hex
        logger.info("device APNs token updated (len=\(hex.count, privacy: .public))")
        registerIfReady()
    }

    func update(ptsTokenHex hex: String) async {
        guard hex != tokens.pts else { return }
        tokens.pts = hex
        logger.info("PTS token updated (len=\(hex.count, privacy: .public))")
        registerIfReady()
    }

    #if os(iOS)
    func registerLiveActivityUpdateToken(
        _ registration: LiveActivityUpdateTokenRegistration
    ) async {
        guard !servesDemoAccount else { return }
        activities.pending[registration.activityId] = registration
        guard !tokens.isEmpty else {
            registerIfReady()
            return
        }
        await ActivityTokenRegistration.perform(registration, on: self)
    }
    #endif

    func registerPassiveDevice() async {
        await DeviceRegistration.registerPassive(on: self)
    }

    func registrationFailed(_ error: Error) {
        status.lastError = "APNs register failed: \(error.localizedDescription)"
        logger.error("APNs registration failed: \(error.localizedDescription, privacy: .private)")
    }

    func uploadHolidayOverride(
        holidayID: Int, notify: Bool, madeAt: EditTime, for signIn: SignIn
    ) async throws -> PushAPI.HolidayOverrideResponse {
        try await requests.apiClient.putHolidayOverride(holidayID: holidayID, notify: notify, madeAt: madeAt, for: signIn)
    }

    func updateServerPushOptOut(_ optOut: Bool) async throws {
        let requests = self.requests, tokenHex = tokens.device, signIn = requests.signIns.currentSignIn
        let task = chains.optOut.append {
            try await requests.sendServerPushOptOut(optOut, deviceToken: tokenHex, for: signIn)
        }
        defer { chains.optOut.finished(task) }
        try await task.value
    }

    func update(_ push: DevicePushSwitch, _ enabled: Bool) async throws {
        let requests = self.requests, signIn = requests.signIns.currentSignIn
        let task = chains.pushes[push, default: RequestChain()].append { try await requests.send(push, enabled, for: signIn) }
        defer { chains.pushes[push]?.finished(task) }
        try await task.value
    }

    func updateCloudSyncEnabled(_ enabled: Bool) async {
        let requests = self.requests, signIn = requests.signIns.currentSignIn
        let task = chains.cloudSync.append { [self] in
            await self.waitOutRunningRegistrations()
            try await requests.sendCloudSyncEnabled(enabled, for: signIn)
        }
        defer { chains.cloudSync.finished(task) }
        _ = try? await task.value
        #if os(iOS)
        if enabled, status.lastError != nil { await registerAgain() }
        #endif
    }

    /// A student's pen pals are paused by either switch going off, so a device with pen pals
    /// turns one off only after the backend took it: the backend then serves them nothing. The
    /// device's own switch goes off in the same turn of the queue, before a write waiting behind
    /// it reads the switches and sends this one as still on.
    func confirmOff(_ which: PenPalPausingSwitch, for signIn: SignIn) async throws {
        let requests = self.requests
        switch which {
        case .tigerSync:
            let task = chains.cloudSync.append { [self] in
                await self.waitOutRunningRegistrations()
                try await requests.sendCloudSyncEnabled(false, for: signIn)
                await CloudSyncPreference.turnOff(for: signIn)
            }
            defer { chains.cloudSync.finished(task) }
            try await task.value
        case .courses:
            let task = chains.syncPreferences.append {
                // The backend can have taken a change whose answer was lost, so the switches are sent again either way.
                Defaults[.syncPreferencesPushPending] = true
                try await requests.sendCourseSyncOff(for: signIn)
                if signIn.isCurrent { Defaults[.syncCourses] = false }
            }
            defer { chains.syncPreferences.finished(task) }
            try await task.value
        }
    }

    var cloudSyncPatchesInLine: Int { chains.cloudSync.inLine }
    var switchesUnderWay: [Task<Void, Error>] { [chains.syncPreferences.last, chains.cloudSync.last].compactMap(\.self) }

    private func waitOutRunningRegistrations() async {
        guard running.isRegistering else { return }
        await withCheckedContinuation { running.cloudSyncPatchesWaiting.append($0) }
    }

    func updateSyncPreferences() async {
        let requests = self.requests
        let task = chains.syncPreferences.append { await requests.sendSyncPreferences() }
        defer { chains.syncPreferences.finished(task) }
        _ = try? await task.value
    }

    func returnedToApp(reportsPermission: Bool) async {
        await registerAgainIfGaveUp()
        guard reportsPermission, !servesDemoAccount else { return }
        await NotificationPermissionReport.sendIfChanged(by: requests, for: requests.signIns.currentSignIn)
    }

    func resendSyncPreferencesIfPending() async {
        guard Defaults[.syncPreferencesPushPending] else { return }
        logger.info("[sync] re-sending sync preferences a failed PATCH left behind")
        await updateSyncPreferences()
    }

    func snapshot() -> PushRegistrationSnapshot {
        PushRegistrationSnapshot(
            ptsTokenLength: tokens.pts?.count ?? 0,
            deviceTokenLength: tokens.device?.count ?? 0,
            lastError: status.lastError,
            lastAttemptFoundNoSession: status.foundNoSession,
            lastRegisteredAt: status.registeredAt
        )
    }

    func awaitPendingRegistration() async {
        while true {
            let attempt = lastAttempt
            let retryTask = retry.task
            await attempt?.value
            await retryTask?.value
            if lastAttempt == attempt, retry.task == retryTask { return }
        }
    }

    @discardableResult
    func unregister() async -> Bool {
        let landed = await unregisterDevice()
        tokens = HeldTokens()
        #if os(iOS)
        activities.removeAll()
        #endif
        retry.cancel()
        retry.attempts = 0
        retry.againIfRunningFails = false
        return landed
    }

    func unregisterDevice(at baseURL: URL? = nil) async -> Bool {
        await requests.unregister(at: baseURL)
    }

    func registerAgain() async {
        retry.attempts = 0
        guard running.inFlight == 0 else {
            retry.againIfRunningFails = true
            return
        }
        retry.cancel()
        #if os(iOS)
        registerIfReady()
        #elseif os(macOS)
        await registerPassiveDevice()
        #endif
    }

    func registerAgainIfGaveUp() async {
        guard status.lastError != nil, registrationGaveUp else { return }
        await registerAgain()
    }

    private var registrationGaveUp: Bool {
        #if os(iOS)
        retry.attempts >= DeviceRetry.maxAttempts
        #else
        running.passive == 0
        #endif
    }

    func registerIfReady() {
        DeviceRegistration.registerIfReady(on: self)
    }
}
