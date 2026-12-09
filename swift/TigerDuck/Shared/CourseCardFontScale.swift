import Foundation
import os
import SwiftUI

nonisolated enum CourseCardFontScale {
    static let minimum: Double = 0.5
    static let maximum: Double = 2.0
    static let step: Double = 0.05
    static let `default`: Double = 1.0
    static let baselineMultiplier: Double = 1.54
    /// A widget's fixed rows are laid out for this multiple of its base sizes, and hold these
    /// scales of it.
    static let widgetMultiplier: Double = 1.4
    static let widgetScales = 0.6...1.2

    static func renderScale(_ scale: Double) -> Double {
        normalize(scale) * baselineMultiplier
    }

    /// A scale past what a widget's rows hold draws at the limit there.
    static func widgetRenderScale(_ scale: Double) -> Double {
        min(max(normalize(scale), widgetScales.lowerBound), widgetScales.upperBound) * widgetMultiplier
    }

    static func normalize(_ value: Double) -> Double {
        let clamped = min(max(value, minimum), maximum)
        let stepped = (clamped / step).rounded() * step
        return min(max(stepped, minimum), maximum)
    }
}

nonisolated final class CourseCardFontScaleStore {
    static let storageKey = "courseCardFontScaleV2"
    static let legacyStorageKey = "courseCardFontScale"

    private let defaults: UserDefaults
    private let logger = Logger(subsystem: "org.ntust.app.TigerDuck", category: "FontScale")

    /// `UserDefaults(suiteName:)` cannot tell: it returns nil only for reserved
    /// names and hands back a process-local store for a group the process has no
    /// entitlement for. See `WidgetSnapshotStore.isAppGroupAvailable(_:)` for the
    static func isAppGroupAvailable(_ identifier: String) -> Bool {
        FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: identifier
        ) != nil
    }

    init(appGroupIdentifier: String = AppUserDefaults.appGroupIdentifier) {
        let requiresSharedContainer = appGroupIdentifier == AppUserDefaults.appGroupIdentifier
        if !requiresSharedContainer || Self.isAppGroupAvailable(appGroupIdentifier),
           let suite = AppUserDefaults.suite(appGroupIdentifier) {
            self.defaults = suite
        } else {
            assertionFailure(
                "App Group suite '\(appGroupIdentifier)' unavailable — verify `com.apple.security.application-groups` is populated in BOTH the TigerDuck app AND TigerDuckWidgets extension entitlements and that the App Group capability is enabled on each target."
            )
            self.defaults = .standard
            logger.error("App Group suite '\(appGroupIdentifier, privacy: .public)' unavailable — course-name font scale will diverge between main app and widget process")
        }
    }

    func read() -> Double {
        // `double(forKey:)` returns 0.0 for a missing key, which would clamp to the
        // minimum. `object(forKey:)` detects the unset case first, so a user who never
        // set a scale gets the default (1.0).
        guard defaults.object(forKey: Self.storageKey) != nil else {
            return migrateLegacyValue() ?? CourseCardFontScale.default
        }
        let raw = defaults.double(forKey: Self.storageKey)
        return CourseCardFontScale.normalize(raw)
    }

    /// The scale the slider was last moved to, or nil when it never was.
    func chosen() -> Double? {
        defaults.object(forKey: Self.storageKey) as? Double ?? migrateLegacyValue()
    }

    /// The legacy key held the scale times this.
    private static let legacyMultiplier = 1.4

    private func migrateLegacyValue() -> Double? {
        guard defaults.object(forKey: Self.legacyStorageKey) != nil else { return nil }
        let migrated = CourseCardFontScale.normalize(
            defaults.double(forKey: Self.legacyStorageKey) / Self.legacyMultiplier
        )
        defaults.set(migrated, forKey: Self.storageKey)
        defaults.removeObject(forKey: Self.legacyStorageKey)
        return migrated
    }

    func write(_ scale: Double) {
        defaults.set(CourseCardFontScale.normalize(scale), forKey: Self.storageKey)
    }
}
