import Foundation
import os

nonisolated enum AppUserDefaults {
    /// The App Group the phone app shares with its widget and Live Activity extensions.
    static let appGroupIdentifier = "group.org.ntust.app.TigerDuck"

    static var standard: UserDefaults { .standard }

    static func suite(_ name: String) -> UserDefaults? {
        UserDefaults(suiteName: name)
    }

    /// `UserDefaults(suiteName:)` cannot tell: for a group without the entitlement it returns a
    /// process-local store, which the extensions never see.
    static func isAppGroupAvailable(_ identifier: String) -> Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier) != nil
    }

    static func sharedSuite(_ name: String) -> UserDefaults {
        if name != appGroupIdentifier || isAppGroupAvailable(name), let suite = suite(name) { return suite }
        assertionFailure("App Group '\(name)' unavailable: both the app and the extension need its entitlement")
        Logger(subsystem: "org.ntust.app.TigerDuck", category: "AppGroup")
            .error("App Group '\(name, privacy: .public)' unavailable: the extensions will not see what the app writes")
        return .standard
    }
}
