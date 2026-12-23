#if os(iOS)
import Defaults
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct SyncedFeatureTests {
    private typealias Screen = SettingsScreen

    @Test("a feature lacks TigerSync and the categories it needs, and the class table brings the assignments back with it")
    func whatIsMissing() {
        func missing(_ feature: SyncedFeature, tigerSync: Bool = true, courses: Bool, assignments: Bool) -> [SyncSwitch] {
            feature.missing(in: SettingsState(isCloudSyncOn: tigerSync, isCourseSyncOn: courses, isAssignmentSyncOn: assignments))
        }
        for feature in SyncedFeature.allCases {
            #expect(missing(feature, courses: true, assignments: true).isEmpty)
            #expect(missing(feature, tigerSync: false, courses: true, assignments: true) == [.tigerSync])
        }
        let assignments: [SyncSwitch] = [.assignments], both: [SyncSwitch] = [.courses, .assignments]
        #expect(missing(.assignmentReminders, courses: true, assignments: false) == assignments)
        #expect(missing(.liveActivityAssignments, courses: true, assignments: false) == assignments)
        #expect(missing(.assignmentReminders, courses: false, assignments: false) == both)
        #expect(missing(.liveActivity, courses: true, assignments: false).isEmpty)
        #expect(missing(.liveActivity, courses: false, assignments: false) == [.courses])
        #expect(missing(.liveActivity, courses: false, assignments: true) == both)
    }

    @Test("a switch stops only the features in use that work on it now")
    func whatStops() async {
        await withExclusiveRealDefaults {
            let preferences = LiveActivityPreferencesStore()
            let saved = (preferences.isLiveActivityEnabled, preferences.showAssignmentScenario, preferences.isAssignmentReminderEnabled)
            defer {
                (preferences.isLiveActivityEnabled, preferences.showAssignmentScenario, preferences.isAssignmentReminderEnabled) = saved
            }
            @MainActor func stops(_ sync: SyncSwitch, on categories: Set<SyncCategory> = Set(SyncCategory.allCases), tigerSync: Bool = true) -> [SyncedFeature] {
                SyncedFeature.stopping(
                    without: sync, of: preferences,
                    policy: SyncPolicy(cloudSyncEnabled: tigerSync, switchedOn: categories, pendingChecks: [])
                )
            }
            (preferences.isLiveActivityEnabled, preferences.showAssignmentScenario, preferences.isAssignmentReminderEnabled) = (true, true, true)

            #expect(stops(.tigerSync) == [.liveActivity, .assignmentReminders])
            #expect(stops(.courses) == [.liveActivity, .assignmentReminders])
            #expect(stops(.assignments) == [.liveActivityAssignments, .assignmentReminders])
            #expect(stops(.courseColors).isEmpty)
            #expect(stops(.courses, on: [.courses]) == [.liveActivity])
            #expect(stops(.courses, tigerSync: false).isEmpty)

            preferences.showAssignmentScenario = false
            #expect(stops(.assignments) == [.assignmentReminders])
            preferences.isAssignmentReminderEnabled = false
            #expect(stops(.assignments).isEmpty)
            preferences.isLiveActivityEnabled = false
            #expect(stops(.tigerSync).isEmpty)
        }
    }

    @Test("the class table's switch shows what hangs on it only while it is on, with the earlier choices kept", arguments: ClubScreensTests.looks)
    func theTree(look: ClubScreensTests.Look) async throws {
        try await withExclusiveRealDefaults {
            try await withAccessibilityAutomation {
                let saved = SyncCategory.allCases.map { Defaults[$0.choice] }
                defer { for (category, on) in zip(SyncCategory.allCases, saved) { Defaults[category.choice] = on } }
                for category in SyncCategory.allCases { Defaults[category.choice] = category != .courseNames }
                let toggles = SyncContentToggles(question: SyncOffQuestion(hasPenPals: { false }), signIn: testSignIn) { _, _ in }
                let window = try ClubScreensTests.show(Form { toggles }, look: look)
                defer { window.isHidden = true }
                let host = try #require(window.rootViewController)
                @MainActor func switches() -> [String: Bool] {
                    let shown = Screen.elements(in: host).filter {
                        $0.accessibilityTraits.contains(.toggleButton) && $0.accessibilityLabel?.isEmpty == false
                    }
                    return Dictionary(shown.map { ($0.accessibilityLabel ?? "", $0.accessibilityValue == "1") }) { first, _ in first }
                }
                let all = Dictionary(uniqueKeysWithValues: ([.courses] + SyncSwitch.underCourses).map {
                    (String(localized: $0.nameKey), $0 != .courseNames)
                })
                try await waitUntil { switches() == all }
                window.saveSnapshot(as: "sync-content-\(look.testDescription)-\(UIDevice.current.systemVersion)")

                Defaults[.syncCourses] = false
                try await waitUntil { switches() == [String(localized: "cloud_sync_class_table"): false] }
                Defaults[.syncCourses] = true
                try await waitUntil { switches() == all }
            }
        }
    }
}
#endif
