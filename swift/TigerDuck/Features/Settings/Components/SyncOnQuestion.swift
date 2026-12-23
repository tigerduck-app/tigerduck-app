import SwiftUI

/// Asks before a feature is turned on along with the sync it needs, then turns on both.
struct TurnOnWithSyncAction {
    fileprivate let ask: (SyncedFeature, @escaping () -> Void) -> Void

    func callAsFunction(_ feature: SyncedFeature, then turnedOn: @escaping () -> Void = {}) {
        ask(feature, turnedOn)
    }

    /// Shows off, and asks when it is turned on.
    func toggle(_ feature: SyncedFeature, then turnedOn: @escaping () -> Void = {}) -> Binding<Bool> {
        Binding(get: { false }, set: { if $0 { ask(feature, turnedOn) } })
    }
}

extension EnvironmentValues {
    @Entry var turnOnWithSync = TurnOnWithSyncAction { _, _ in }
}

extension View {
    func syncOnQuestion(turnedOn: @escaping () -> Void = {}) -> some View {
        modifier(SyncOnQuestion(turnedOn: turnedOn))
    }
}

extension SyncedFeature {
    var name: String {
        switch self {
        case .liveActivity: SettingsRow.liveActivity.label
        case .liveActivityAssignments:
            [SettingsRow.liveActivity.label, String(localized: "live_activity_status_assignment_short")].joined(separator: " › ")
        case .assignmentReminders: SettingsRow.assignmentReminders.label
        }
    }
}

struct SyncOnAsked {
    let feature: SyncedFeature
    let missing: [SyncSwitch]
    let signIn: SignIn?
    let then: () -> Void

    var title: String { String(format: String(localized: "sync_on_title"), feature.name) }

    var message: String {
        let names = missing.filter { $0 != .tigerSync }.map { String(localized: $0.nameKey) }
        return [
            missing.contains(.tigerSync) ? String(localized: "sync_on_tigersync_too") : nil,
            String.naming(names, oneKey: "sync_on_syncs_one", twoKey: "sync_on_syncs_two"),
        ].compactMap(\.self).joined(separator: "\n")
    }
}

private struct SyncOnQuestion: ViewModifier {
    let turnedOn: () -> Void
    @Environment(\.settingsState) private var state
    @Environment(AppEnvironment.self) private var app: AppEnvironment?
    @State private var asked: SyncOnAsked?

    func body(content: Content) -> some View {
        content
            .environment(\.turnOnWithSync, TurnOnWithSyncAction { feature, then in
                asked = SyncOnAsked(
                    feature: feature, missing: feature.missing(in: state), signIn: app?.authService.session.currentSignIn, then: then
                )
            })
            .alert(
                asked?.title ?? "", isPresented: Binding(get: { asked != nil }, set: { if !$0 { asked = nil } }), presenting: asked
            ) { asked in
                Button(String(localized: "action_turn_on")) { turnOn(asked) }
                Button(String(localized: "action_cancel"), role: .cancel) {}
            } message: { asked in
                Text(asked.message)
            }
    }

    private func turnOn(_ asked: SyncOnAsked) {
        guard let app, let signIn = asked.signIn, signIn.isCurrent else { return }
        SyncSwitches(app: app, signIn: signIn).set(asked.missing, to: true)
        asked.feature.turnOn(in: app.liveActivity.preferences)
        turnedOn()
        asked.then()
    }
}
