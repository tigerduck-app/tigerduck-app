import Foundation
import UserNotifications
import os

/// `UNUserNotificationCenter` holds its delegate weakly, so `PushAppDelegate` keeps the strong reference.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    /// A tap that launches the app can reach `didReceive` before any view appears.
    var routeTap: ((UNNotificationResponse) -> Void)? {
        didSet {
            guard routeTap != nil, !pendingResponses.isEmpty else { return }
            let drained = pendingResponses
            pendingResponses.removeAll()
            for r in drained { routeTap?(r) }
        }
    }

    var allowForegroundPresentation: ((UNNotification) -> UNNotificationPresentationOptions)?

    /// Buffer for responses delivered before `routeTap` is wired. UN
    /// dispatches its delegate callbacks on main and SwiftUI bodies/
    /// onAppear also run on main, so this array is only ever touched
    /// from the main thread — no extra synchronization needed.
    private var pendingResponses: [UNNotificationResponse] = []

    private let logger = Logger(
        subsystem: "org.ntust.app.TigerDuck",
        category: "Push.Delegate"
    )

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let opts = allowForegroundPresentation?(notification) ?? [.banner, .sound, .list]
        completionHandler(opts)
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if let routeTap {
            routeTap(response)
        } else {
            pendingResponses = [response]
        }
        completionHandler()
    }
}
