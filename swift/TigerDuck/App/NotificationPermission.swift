import os
import UserNotifications

nonisolated enum NotificationPermission {
    static func requestIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    static func isGranted() async -> Bool {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        return status != .denied && status != .notDetermined
    }

    static func isDenied() async -> Bool {
        let denied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
        lastRead.withLock { $0 = denied }
        return denied
    }

    static var lastKnownDenied: Bool { lastRead.withLock { $0 } }

    private static let lastRead = OSAllocatedUnfairLock(initialState: false)
}
