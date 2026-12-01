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

    /// Sends the permission when it differs from the one the last register or report carried. Before
    /// a register has carried one, the next register sends it.
    static func sendIfChanged(by requests: PushDeviceRequests, for signIn: SignIn) async {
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
