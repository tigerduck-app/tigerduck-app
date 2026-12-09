#if os(iOS)
import ActivityKit
import Foundation
import os
import UIKit

@MainActor
final class PushTokenRelay {
    struct Source: Sendable {
        var isEnabled: @Sendable () -> Bool
        /// False when the wait ends with Live Activities still off.
        var waitUntilEnabled: @Sendable () async -> Bool
        var heldToken: @Sendable () -> Data?
        var eachUpdate: @Sendable (_ relay: @Sendable (Data) async -> Void) async -> Void
    }

    private let registration: PushRegistrationService
    private let source: Source
    private(set) nonisolated(unsafe) var task: Task<Void, Never>?
    private nonisolated(unsafe) var returnObserver: (any NSObjectProtocol)?
    private nonisolated(unsafe) var heldTask: Task<Void, Never>?
    private let logger = Logger(subsystem: "org.ntust.app.TigerDuck", category: "Push.Relay")

    init(registration: PushRegistrationService, source: Source = .activityKit) {
        self.registration = registration
        self.source = source
    }

    func start() {
        guard task == nil else { return }
        returnObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.relayHeldToken() }
        }

        let registration = self.registration
        let source = self.source
        let logger = self.logger
        task = Task.detached(priority: .utility) {
            guard await source.waitUntilEnabled(), !Task.isCancelled else { return }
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
        returnObserver.map(NotificationCenter.default.removeObserver)
        returnObserver = nil
    }

    deinit {
        task?.cancel()
        heldTask?.cancel()
        returnObserver.map(NotificationCenter.default.removeObserver)
    }
}

extension PushTokenRelay.Source {
    static let activityKit = Self(
        isEnabled: { ActivityAuthorizationInfo().areActivitiesEnabled },
        waitUntilEnabled: {
            let authorization = ActivityAuthorizationInfo()
            guard !authorization.areActivitiesEnabled else { return true }
            for await isEnabled in authorization.activityEnablementUpdates where isEnabled { return true }
            return false
        },
        heldToken: { Activity<TigerDuckActivityAttributes>.pushToStartToken },
        eachUpdate: { relay in
            for await token in Activity<TigerDuckActivityAttributes>.pushToStartTokenUpdates { await relay(token) }
        }
    )
}
#endif
