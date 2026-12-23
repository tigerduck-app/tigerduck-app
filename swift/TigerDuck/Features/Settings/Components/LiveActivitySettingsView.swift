import ActivityKit
import SwiftUI

struct LiveActivitySettingsView: View {
    @Bindable var store: LiveActivityPreferencesStore
    @Environment(AppEnvironment.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.settingsState) private var state
    @Environment(\.turnOnWithSync) private var turnOnWithSync
    @State private var showResetConfirmation = false
    @State private var resetFeedbackTrigger = 0
    @State private var liveActivitiesEnabled = true

    var body: some View {
        Form {
            if let gap = Self.permissionGapStatus(liveActivitiesEnabled: liveActivitiesEnabled) {
                Section {
                    NavigationLink {
                        NotificationPermissionSettingsView()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: gap.systemImage)
                                .foregroundStyle(gap.color)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(String(localized: "notification_permission_settings_nav_title"))
                                    .foregroundStyle(.primary)
                                Text(gap.text)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            Section {
                let enable = String(localized: "live_activity_settings_enable_toggle")
                Toggle(enable, isOn: $store.isLiveActivityEnabled)
                    .settingsItem(enable)
            } footer: {
                Text(String(localized: "live_activity_settings_footer"))
            }

            let scenarios = String(localized: "live_activity_settings_section_display_scenarios")
            Section(scenarios) {
                let inClass = String(localized: "live_activity_status_in_class")
                let preparing = String(localized: "live_activity_status_class_preparing")
                let assignment = String(localized: "live_activity_status_assignment_short")
                Toggle(inClass, isOn: $store.showInClassScenario)
                    .settingsItem(inClass, section: scenarios)
                Toggle(preparing, isOn: $store.showClassPreparingScenario)
                    .settingsItem(preparing, section: scenarios)
                Toggle(assignment, isOn: syncsAssignments
                    ? $store.showAssignmentScenario : turnOnWithSync.toggleShownOff(.liveActivityAssignments))
                    .settingsItem(assignment, section: scenarios)
            }
            .disabled(!store.isLiveActivityEnabled)

            let timing = String(localized: "live_activity_settings_section_timing")
            Section(timing) {
                let warning = String(localized: "live_activity_settings_assignment_warning")
                let preparing = String(localized: "live_activity_status_class_preparing")
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(warning)
                        Spacer()
                        Text(Self.formatHoursAndMinutes(store.assignmentLiveActivityLeadTime))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(
                        value: $store.assignmentLiveActivityLeadTime,
                        in: 3600 ... LiveActivityPreferencesStore.maximumAssignmentLeadTime,
                        step: 1800
                    )
                }
                .disabled(!syncsAssignments)
                .settingsItem(warning, section: timing)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(preparing)
                        Spacer()
                        Text(Self.formatHoursAndMinutes(store.classPreparingLeadTime))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(
                        value: $store.classPreparingLeadTime,
                        in: LiveActivityPreferencesStore.minimumClassPreparingLeadTime
                            ... LiveActivityPreferencesStore.maximumClassPreparingLeadTime,
                        step: 5 * 60
                    )
                }
                .settingsItem(preparing, section: timing)
            }
            .disabled(!store.isLiveActivityEnabled)

            Section {
                let reset = String(localized: "live_activity_settings_reset_defaults")
                Button(reset, role: .destructive) {
                    showResetConfirmation = true
                }
                .confirmationDialog(
                    String(localized: "live_activity_settings_reset_confirm_title"),
                    isPresented: $showResetConfirmation,
                    titleVisibility: .visible
                ) {
                    Button(String(localized: "action_reset"), role: .destructive) {
                        store.resetToDefaults()
                        resetFeedbackTrigger &+= 1
                    }
                    Button(String(localized: "action_cancel"), role: .cancel) {}
                } message: {
                    Text(String(localized: "live_activity_settings_reset_confirm_message"))
                }
                .sensoryFeedback(.success, trigger: resetFeedbackTrigger)
                .settingsItem(reset)
            }
        }
        .navigationTitle(String(localized: "live_activity_settings_nav_title"))
        .reenableConflictAlert()
        .task {
            app.notificationSettings.reconcile()
            refreshLiveActivityAuthorization()
        }
        .onChange(of: scenePhase) { _, newPhase in
            // Re-read after a trip to Settings, as `NotificationPermissionSettingsView`
            // does. This also fires while that screen is pushed on top, so the row is
            // right when the user pops back; `.task` does not re-run on a pop.
            if newPhase == .active {
                refreshLiveActivityAuthorization()
            }
        }
    }

    private var syncsAssignments: Bool { SyncedFeature.liveActivityAssignments.missing(in: state).isEmpty }

    private func refreshLiveActivityAuthorization() {
        liveActivitiesEnabled = ActivityAuthorizationInfo().areActivitiesEnabled
    }

    /// The link row's state, or `nil` to show nothing when the user is not blocked.
    /// The only gate is `ActivityAuthorizationInfo().areActivitiesEnabled`: when it is
    /// false, `LiveActivityCoordinator.apply` requests nothing. Notification
    /// authorization is not a gate, unlike on Android: on iOS `Activity.request`
    /// succeeds with notifications denied, so a warning would sit on a working screen.
    /// Static and taking a `Bool` so `LiveActivitySettingsViewTests` can pin the
    /// decision without constructing a view, store or environment.
    /// See docs/decisions/0011-live-activity-permission-gate.md.
    static func permissionGapStatus(
        liveActivitiesEnabled: Bool
    ) -> NotificationPermissionSettingsView.RowStatus? {
        switch NotificationPermissionSettingsView.liveActivityPermissionStatus(
            enabled: liveActivitiesEnabled
        ) {
        case .granted: return nil
        case .notGranted: return .notGranted
        }
    }

    static func formatHoursAndMinutes(_ interval: TimeInterval) -> String {
        let totalMinutes = Int(interval / 60)
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours == 0 { return String(format: String(localized: "live_activity_settings_minutes_label"), minutes) }
        if minutes == 0 { return String(format: String(localized: "live_activity_settings_hours_label"), hours) }
        return String(format: String(localized: "live_activity_settings_hours_minutes_label"), hours, minutes)
    }
}
