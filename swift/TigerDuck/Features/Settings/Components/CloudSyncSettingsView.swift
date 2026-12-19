import Defaults
import SwiftUI

struct CloudSyncSettingsView: View {
    private struct RegistrationStatus {
        let isRegistered: Bool
        let lastError: String?
        let deviceId: String
    }

    @Environment(AppEnvironment.self) private var app
    @AccountDefault(.cloudSyncEnabled) private var syncEnabled
    @Default(.syncCourses) private var syncCourses
    @Default(.syncCourseColors) private var syncCourseColors
    @Default(.syncCourseNames) private var syncCourseNames
    @Default(.syncAssignments) private var syncAssignments
    @Default(.serverPushUserOptOut) private var serverPushOptOut
    @State private var serverPushOptOutFailed: Bool = false
    @State private var serverPushOptOutTask: Task<Void, Never>?
    @State private var status: RegistrationStatus?
    @State private var asksToSignInAgain = false
    @State private var statusRefreshTimer: Timer?
    @State private var syncOff = SyncOffQuestion()

    var body: some View {
        Form {
            Section {
                let essential = String(localized: "sync_essential_toggle")
                Toggle(essential, isOn: .constant(true))
                    .disabled(true)
                    .settingsItem(essential)
            } footer: {
                Text(String(localized: "sync_essential_footer"))
            }

            Section {
                let courses = String(localized: "sync_courses_toggle")
                Toggle(courses, isOn: syncOff.binding(.tigerSync, app.cloudSyncSwitch, for: app.authService.session.currentSignIn))
                    .disabled(syncOff.isSending)
                    .settingsItem(courses)
                    .onChange(of: syncEnabled) { old, newValue in
                        if newValue && !old {
                            if syncCourses { app.conflicts.markCategoryReenabled(.courses) }
                            if syncCourseColors { app.conflicts.markCategoryReenabled(.courseColors) }
                            if syncCourseNames { app.conflicts.markCategoryReenabled(.courseNames) }
                            if syncAssignments { app.conflicts.markCategoryReenabled(.assignments) }
                            app.conflicts.checkPendingConflicts()
                        }
                    }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(localized: "sync_courses_footer"))
                    Text(String(localized: "sync_courses_footer_platform_note"))
                }
            }

            Section {
                let content = String(localized: "sync_content_nav_label")
                NavigationLink(content) {
                    SettingsDestination.syncContent.view
                }
                .settingsItem(content)
            }

            Section {
                let serverPush = String(localized: "settings_server_push_label")
                Toggle(serverPush, isOn: serverPushBinding)
                    .settingsItem(serverPush)
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(localized: "settings_server_push_footer"))
                    if serverPushOptOutFailed {
                        Text(String(localized: "settings_server_push_update_failed"))
                            .foregroundStyle(TigerDuckTheme.Tint.orange)
                    }
                }
            }

            let statusTitle = String(localized: "sync_status_nav_label")
            Section(statusTitle) {
                if let s = status {
                    let registered = String(localized: "sync_status_device_registered")
                    let deviceID = String(localized: "cloud_sync_device_id")
                    syncStatusRow(
                        label: registered,
                        ok: s.isRegistered,
                        okText: String(localized: "push_server_status_done"),
                        badText: String(localized: "push_server_pending_incomplete")
                    )
                    .settingsItem(registered, section: statusTitle)
                    if asksToSignInAgain {
                        signInAgainRow
                    } else if let err = s.lastError {
                        LabeledContent(String(localized: "push_server_latest_error")) {
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(.red)
                                .textSelection(.enabled)
                        }
                    }
                    LabeledContent(deviceID) {
                        Text(s.deviceId)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    .settingsItem(deviceID, section: statusTitle)
                }
            }

            TigerSyncLinksSection()
        }
        .navigationTitle(String(localized: "cloud_sync_title"))
        .task { await refreshStatusSnapshot() }
        .onAppear {
            app.conflicts.checkPendingConflicts()
            startStatusRefreshTimer()
        }
        .onDisappear {
            app.conflicts.checkPendingConflicts()
            stopStatusRefreshTimer()
        }
        .reenableConflictAlert()
        .syncOffQuestion(syncOff) {
            syncOff.turnOff($0, send: app.pushSchedule.confirmOff)
        }
    }

    private var serverPushBinding: Binding<Bool> {
        Binding(
            get: { !serverPushOptOut },
            set: { isOn in
                serverPushOptOutTask?.cancel()
                serverPushOptOutTask = Task {
                    do {
                        try await app.pushSchedule.updateServerPushOptOut(!isOn)
                        guard !Task.isCancelled else { return }
                        serverPushOptOutFailed = false
                    } catch {
                        guard !Task.isCancelled else { return }
                        serverPushOptOutFailed = true
                    }
                }
            }
        )
    }

    /// Registered means the server accepted this device, which is what
    /// `lastRegisteredAt` records — the Mac account tab reads the same. A
    /// push-to-start token only exists while Live Activities are on, so its
    /// length said nothing about whether reminders can reach here.
    @ViewBuilder
    private func syncStatusRow(label: String, ok: Bool, okText: String, badText: String) -> some View {
        LabeledContent(label) {
            HStack(spacing: 6) {
                Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(ok ? .green : .orange)
                Text(ok ? okText : badText)
                    .foregroundStyle(.secondary)
                    .font(.caption)
            }
        }
    }

    private var signInAgainRow: some View {
        HStack {
            Text(String(localized: "common_auto_sign_in_failed"))
            Spacer()
            Button(String(localized: "action_sign_in_again")) {
                app.router.presentNTUSTLogin()
            }
            .font(.callout.weight(.semibold))
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
    }

    private func refreshStatusSnapshot() async {
        let snapshot = await app.pushCoordinator.currentSnapshot()
        asksToSignInAgain = await app.authService.asksToSignInAgain(
            syncEnabled: syncEnabled, after: snapshot.registration
        )
        status = RegistrationStatus(
            isRegistered: snapshot.registration.lastRegisteredAt != nil,
            lastError: snapshot.registration.lastError,
            deviceId: snapshot.uuid
        )
    }

    private func startStatusRefreshTimer() {
        statusRefreshTimer?.invalidate()
        statusRefreshTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            Task { await refreshStatusSnapshot() }
        }
    }

    private func stopStatusRefreshTimer() {
        statusRefreshTimer?.invalidate()
        statusRefreshTimer = nil
    }
}

struct TigerSyncLinksSection: View {
    var body: some View {
        Section {
            link(AppURLs.learnMoreTigerSync, String(localized: "settings_learn_more_backend"), systemImage: "server.rack")
            link(AppURLs.privacyPolicy, String(localized: "onboarding_privacy_policy_label"), systemImage: "hand.raised.fill")
            link(AppURLs.deleteAccount, String(localized: "onboarding_privacy_delete_account_label"), systemImage: "trash")
        }
    }

    private func link(_ url: URL, _ title: String, systemImage: String) -> some View {
        Link(destination: url) {
            Label(title, systemImage: systemImage)
        }
        .settingsItem(title)
    }
}

struct ReenableConflictAlert: ViewModifier {
    @Environment(AppEnvironment.self) private var app

    func body(content: Content) -> some View {
        content.alert(
            String(localized: "sync_conflict_title"),
            isPresented: app.conflicts.reenableAlertIsPresented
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
    }
}

extension View {
    func reenableConflictAlert() -> some View {
        modifier(ReenableConflictAlert())
    }
}
