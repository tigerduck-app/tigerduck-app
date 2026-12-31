#if os(iOS)
import Foundation

@MainActor
enum SchoolMailBootstrap {
    static func install(
        account: MailAccountManager? = nil,
        notifier: MailNotifier = MailChecker.shared.notifier
    ) {
        // Swift 5 mode type-checks a default argument outside the main actor (SE-0411 is off).
        let account = account ?? .shared
        guard SchoolMailAvailability.isEnabled else { return }
        SchoolMailCharsetHook.install()
        Task { _ = await NotificationPermission.isDenied() }
        account.resumeInterruptedCacheWipe()
        _ = MailSeenSender.shared
        account.listeners.signedIn = {
            BackgroundRefresh.update()
            Task { await NotificationPermission.requestIfNeeded() }
        }
        account.listeners.signedOut = {
            BackgroundRefresh.update()
            Task { await notifier.removeAll() }
        }
        account.listeners.authFailed = {
            BackgroundRefresh.update()
            Task { await notifier.notifyAuthFailure() }
        }
        account.listeners.notificationsEnabled = {
            BackgroundRefresh.update()
            Task { await NotificationPermission.requestIfNeeded() }
        }
        account.listeners.notificationsDisabled = {
            BackgroundRefresh.update()
            Task { await notifier.removeAll() }
        }
    }

    static func sceneDidBecomeActive() {
        guard SchoolMailAvailability.isEnabled else { return }
        Task { _ = await NotificationPermission.isDenied() }
        Task { await MailForegroundCheck.runIfDue() }
        MailSeenSender.shared.send()
    }
}
#endif
