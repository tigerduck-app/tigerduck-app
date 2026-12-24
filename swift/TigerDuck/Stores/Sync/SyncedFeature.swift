import Foundation

/// A feature that works on what TigerSync uploads.
nonisolated enum SyncedFeature: CaseIterable, Sendable {
    case liveActivity, liveActivityAssignments, assignmentReminders

    private var needs: Set<SyncCategory> {
        switch self {
        case .liveActivity: [.courses]
        case .liveActivityAssignments, .assignmentReminders: [.courses, .assignments]
        }
    }

    /// What has to start syncing for the feature to work. The class table brings the assignments
    /// back with it when their own choice is still on, so they count too.
    func missing(syncsTigerSync: Bool, choosesCourses: Bool, choosesAssignments: Bool) -> [SyncSwitch] {
        let needsAssignments = needs.contains(.assignments)
        var switches: [SyncSwitch] = syncsTigerSync ? [] : [.tigerSync]
        if !choosesCourses {
            switches += needsAssignments || choosesAssignments ? [.courses, .assignments] : [.courses]
        } else if needsAssignments, !choosesAssignments {
            switches.append(.assignments)
        }
        return switches
    }
}

#if os(iOS)
@MainActor
extension SyncedFeature {
    /// What the student uses now and loses once the switch is off.
    static func stopping(
        without sync: SyncSwitch, of preferences: LiveActivityPreferencesStore, policy: SyncPolicy = .current
    ) -> [SyncedFeature] {
        let stops = allCases.filter { feature in
            feature.isOn(in: preferences) && policy.cloudSyncEnabled && feature.needs.isSubset(of: policy.switchedOn)
                && sync.category.map(feature.needs.contains) ?? true
        }
        return stops.contains(.liveActivity) ? stops.filter { $0 != .liveActivityAssignments } : stops
    }

    private func isOn(in preferences: LiveActivityPreferencesStore) -> Bool {
        switch self {
        case .liveActivity: preferences.isLiveActivityEnabled
        case .liveActivityAssignments: preferences.isLiveActivityEnabled && preferences.showAssignmentScenario
        case .assignmentReminders: preferences.isAssignmentReminderEnabled
        }
    }

    func turnOn(in preferences: LiveActivityPreferencesStore) {
        switch self {
        case .liveActivity: preferences.isLiveActivityEnabled = true
        case .liveActivityAssignments: preferences.showAssignmentScenario = true
        case .assignmentReminders: preferences.isAssignmentReminderEnabled = true
        }
    }
}
#endif
