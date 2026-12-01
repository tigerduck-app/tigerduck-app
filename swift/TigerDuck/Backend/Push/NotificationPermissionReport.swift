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

    /// Sends the permission when it differs from the one the last register or report carried.
    static func sendIfChanged(by requests: PushDeviceRequests) async {
        guard let permission = await requests.notificationPermission(),
              permission != Defaults[.notificationPermissionReported],
              await requests.apiClient.hasAuthSession() else { return }
        do {
            _ = try await requests.apiClient.updateDevicePreferences(
                deviceId: requests.identity.storedUUID(), notificationPermission: permission,
                for: requests.signIns.currentSignIn
            )
            Defaults[.notificationPermissionReported] = permission
        } catch {
            requests.logger.error("notification permission PATCH failed: \(error.localizedDescription, privacy: .private)")
        }
    }
}
