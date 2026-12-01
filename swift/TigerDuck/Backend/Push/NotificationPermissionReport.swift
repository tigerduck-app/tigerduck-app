import Defaults
import Foundation
import UserNotifications
import os

/// The system's notification permission as register and preferences send it, which the portal's
/// Student page and push check read.
nonisolated enum NotificationPermissionReport {
    /// Nil until the app has asked, which the backend reads as no change.
    static func current() async -> String? {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .authorized: "allowed"
        case .denied: "denied"
        case .provisional: "provisional"
        default: nil
        }
    }

    @MainActor private static var queue: Task<Void, Never>?

    /// Sends the permission when it differs from the one the last register or report carried. Before
    /// a register has carried one, the next register sends it. Reports run one at a time, each
    /// reading both values when its turn comes.
    @MainActor
    static func sendIfChanged(by requests: PushDeviceRequests, for signIn: SignIn) async {
        let previous = queue
        let report = Task {
            await previous?.value
            await send(by: requests, for: signIn)
        }
        queue = report
        await report.value
    }

    private static func send(by requests: PushDeviceRequests, for signIn: SignIn) async {
        guard let reported = Defaults[.notificationPermissionReported],
              let permission = await requests.notificationPermission(), permission != reported,
              await requests.apiClient.hasAuthSession() else { return }
        do {
            _ = try await requests.apiClient.updateDevicePreferences(
                deviceId: requests.identity.storedUUID(), notificationPermission: permission, for: signIn
            )
            if signIn.isCurrent { Defaults[.notificationPermissionReported] = permission }
        } catch {
            requests.logger.error("notification permission PATCH failed: \(error.localizedDescription, privacy: .private)")
        }
    }
}
