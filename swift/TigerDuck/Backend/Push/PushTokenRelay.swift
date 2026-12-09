#if os(iOS)
import ActivityKit
import Foundation
import os

@MainActor
final class PushTokenRelay {
    struct Source: Sendable {
        var isEnabled: @Sendable () -> Bool
        var waitUntilEnabled: @Sendable () async -> Void
        var heldToken: @Sendable () -> Data?
        var eachUpdate: @Sendable (_ relay: @Sendable (Data) async -> Void) async -> Void
    }

    private let registration: PushRegistrationService
    private let source: Source
    private(set) nonisolated(unsafe) var task: Task<Void, Never>?
    private nonisolated(unsafe) var heldTask: Task<Void, Never>?
    private let logger = Logger(subsystem: "org.ntust.app.TigerDuck", category: "Push.Relay")

    init(registration: PushRegistrationService, source: Source = .activityKit) {
        self.registration = registration
        self.source = source
    }

    func start() {
        guard task == nil else { return }
        let registration = self.registration
        let source = self.source
        let logger = self.logger
        task = Task.detached(priority: .utility) {
            await source.waitUntilEnabled()
            guard !Task.isCancelled, source.isEnabled() else { return }
            // `pushToStartTokenUpdates` reports a token when it changes, and the backend drops
            // its copy at a sign-out and when APNs refuses it.
            await Self.relay(source.heldToken(), to: registration, logger: logger)
            await source.eachUpdate { await Self.relay($0, to: registration, logger: logger) }
            logger.info("PTS token stream ended")
        }
    }

    @discardableResult
    func relayHeldToken() -> Task<Void, Never>? {
        guard task != nil, source.isEnabled(), let token = source.heldToken() else { return nil }
        let registration = self.registration
        let logger = self.logger
        heldTask?.cancel()
        heldTask = Task { await Self.relay(token, to: registration, logger: logger) }
        return heldTask
    }

    private nonisolated static func relay(
        _ token: Data?, to registration: PushRegistrationService, logger: Logger
    ) async {
        guard !Task.isCancelled, let hex = token?.hexEncodedString() else { return }
        logger.info("received PTS token (len=\(hex.count, privacy: .public))")
        await registration.update(ptsTokenHex: hex)
    }

    func stop() {
        task?.cancel()
        task = nil
        heldTask?.cancel()
        heldTask = nil
    }

    deinit {
        task?.cancel()
        heldTask?.cancel()
    }
}

extension PushTokenRelay.Source {
    static let activityKit = Self(
        isEnabled: { ActivityAuthorizationInfo().areActivitiesEnabled },
        waitUntilEnabled: {
            let authorization = ActivityAuthorizationInfo()
            guard !authorization.areActivitiesEnabled else { return }
            for await isEnabled in authorization.activityEnablementUpdates where isEnabled { return }
        },
        heldToken: { Activity<TigerDuckActivityAttributes>.pushToStartToken },
        eachUpdate: { relay in
            for await token in Activity<TigerDuckActivityAttributes>.pushToStartTokenUpdates { await relay(token) }
        }
    )
}
#else
/// macOS starts no Live Activity, so it has no token to relay.
@MainActor
final class PushTokenRelay {
    init(registration: PushRegistrationService) {}
    func start() {}
    func relayHeldToken() {}
    func stop() {}
}
#endif
