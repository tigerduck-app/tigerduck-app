#if os(macOS)
import AppKit
import UserNotifications
import os

final class MacPushAppDelegate: NSObject, NSApplicationDelegate, PushTokenSource {
    var forwardToken: ((Data) -> Void)? { get { tokens.forward } set { tokens.forward = newValue } }
    var forwardError: ((Error) -> Void)? { get { errors.forward } set { errors.forward = newValue } }
    var onSyncTrigger: (() async -> FullSyncOutcome)?

    private let tokens = HeldUntilForwarded<Data>()
    private let errors = HeldUntilForwarded<Error>()

    var notificationDelegate: NotificationDelegate?

    private let logger = Logger(subsystem: "org.ntust.app.TigerDuck", category: "Push.MacDelegate")

    func applicationDidFinishLaunching(_ notification: Notification) {
        let nd = NotificationDelegate()
        UNUserNotificationCenter.current().delegate = nd
        self.notificationDelegate = nd
    }

    func application(_ application: NSApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        logger.info("APNs registered (len=\(deviceToken.count, privacy: .public))")
        tokens.send(deviceToken)
    }

    func application(_ application: NSApplication,
                     didFailToRegisterForRemoteNotificationsWithError error: Error) {
        logger.error("APNs registration failed: \(error.localizedDescription, privacy: .private)")
        errors.send(error)
    }

    func application(_ application: NSApplication,
                     didReceiveRemoteNotification userInfo: [String: Any]) {
        if userInfo["kind"] as? String == "sync_trigger" {
            logger.info("Silent sync trigger received")
            Task { _ = await onSyncTrigger?() }
        }
    }
}
#endif
