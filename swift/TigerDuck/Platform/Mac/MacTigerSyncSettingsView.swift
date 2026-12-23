#if os(macOS)
import SwiftUI

struct MacTigerSyncSettingsView: View {
    @Environment(AppEnvironment.self) private var app
    @State private var snapshot: PushDiagnostic?
    @State private var asksToSignInAgain = false
    @State private var showSignIn = false
    @State private var refreshTimer: Timer?
    @State private var syncOff = SyncOffQuestion()

    var body: some View {
        @Bindable var state = app
        @Bindable var conflicts = app.conflicts
        let signIn = app.authService.session.currentSignIn
        Form {
            Section {
                Toggle(String(localized: "sync_essential_toggle"), isOn: .constant(true))
                    .disabled(true)
            } footer: {
                Text(String(localized: "sync_essential_footer"))
            }

            Section {
                Toggle(String(localized: "sync_courses_toggle"), isOn: syncOff.binding(
                    .tigerSync, SyncSwitches(app: app, signIn: signIn).tigerSync, for: signIn
                ))
                .disabled(syncOff.isSending)
            } footer: {
                Text(String(localized: "sync_courses_footer"))
            }

            if state.cloudSyncEnabled {
                Section(String(localized: "sync_content_nav_label")) {
                    SyncContentToggles(question: syncOff, signIn: signIn) { SyncSwitches(app: app, signIn: signIn).set($0, to: $1) }
                }
            }

            MacSyncStatusSection(snapshot: snapshot, signIn: signIn, asksToSignInAgain: asksToSignInAgain) { showSignIn = true }

            Section {
                Link(destination: AppURLs.learnMoreTigerSync) {
                    Label(String(localized: "settings_learn_more_backend"), systemImage: "server.rack")
                }
                Link(destination: AppURLs.privacyPolicy) {
                    Label(String(localized: "onboarding_privacy_policy_label"), systemImage: "hand.raised.fill")
                }
                Link(destination: AppURLs.deleteAccount) {
                    Label(String(localized: "onboarding_privacy_delete_account_label"), systemImage: "trash")
                }
            }
        }
        .formStyle(.grouped)
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await refreshSnapshot() }
        .onAppear {
            refreshTimer?.invalidate()
            refreshTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
                Task { @MainActor in await refreshSnapshot() }
            }
            app.conflicts.checkPendingConflicts()
        }
        .onDisappear {
            refreshTimer?.invalidate()
            refreshTimer = nil
            app.conflicts.checkPendingConflicts()
        }
        .alert(
            String(localized: "sync_conflict_title"),
            isPresented: SyncConflicts.reenableAlertIsPresented($conflicts.reenableConflict)
        ) {
            Button(String(localized: "sync_conflict_use_server")) {
                app.conflicts.resolveReenableConflict(keepLocal: false)
            }
            Button(String(localized: "sync_conflict_use_local")) {
                app.conflicts.resolveReenableConflict(keepLocal: true)
            }
        } message: {
            Text(String(localized: "sync_conflict_reenable_message"))
            + Text("\n")
            + Text(app.conflicts.reenableConflict?.description ?? "")
        }
        .syncOffQuestion(syncOff) { syncOff.turnOff($0, send: app.pushSchedule.confirmOff) }
        .sheet(isPresented: $showSignIn) {
            MacLoginView(showsSkipButton: false, onSignedIn: { showSignIn = false })
                .frame(minWidth: 460, idealWidth: 520, minHeight: 520, idealHeight: 560)
        }
    }

    private func refreshSnapshot() async {
        let current = await app.pushCoordinator.currentSnapshot()
        asksToSignInAgain = await app.authService.asksToSignInAgain(
            syncEnabled: app.cloudSyncEnabled, after: current.registration
        )
        snapshot = current
    }
}
#endif
