#if os(iOS)
import Foundation
import os
import UserNotifications

nonisolated enum MailForegroundCheck {
    static func isDue(lastCheck: Date?, now: Date, throttle: TimeInterval = MailConstants.foregroundCheckThrottle) -> Bool {
        FreshnessPolicy(lifetime: throttle).isDue(after: lastCheck, now: now)
    }

    static func runIfDue(prefs: any MailPreferences = MailSettingsStore.shared, now: Date = Date()) async {
        guard SchoolMailAvailability.isEnabled, isDue(lastCheck: prefs.lastCheckAt, now: now) else { return }
        _ = await MailChecker.shared.check()
    }
}
#endif
