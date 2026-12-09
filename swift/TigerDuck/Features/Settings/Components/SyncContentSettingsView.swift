import Defaults
import SwiftUI

struct SyncContentSettingsView: View {
    @Environment(AppEnvironment.self) private var app
    @AccountDefault(.cloudSyncEnabled) private var cloudSyncEnabled
    @Default(.syncAssignments) private var syncAssignments
    @Default(.syncAssignmentReminders) private var syncAssignmentReminders
    @Default(.syncLiveActivity) private var syncLiveActivity
    @Default(.syncCourses) private var syncCourses
    @Default(.syncCourseColors) private var syncCourseColors
    @Default(.syncCourseNames) private var syncCourseNames
    @State private var syncOff = SyncOffQuestion()

    /// The backend pauses and resumes pen pals by this device's course switch, once it holds it.
    private func readPenPals(after sent: Task<Void, Never>, for signIn: SignIn) {
        guard ImportedClassTableStore.shared.hasPenPals else { return }
        SchoolRefresh.penPals(for: signIn, after: sent)
    }

    var body: some View {
        let signIn = app.authService.session.currentSignIn
        // A switch changed while a confirmed turn-off is out would send the course switch as still on.
        return Form {
            Section {
                if cloudSyncEnabled {
                    toggle("cloud_sync_assignments", isOn: $syncAssignments)
                        .onChange(of: syncAssignments) { old, new in
                            if new && !old {
                                app.conflicts.markCategoryReenabled(.assignments)
                                app.conflicts.checkPendingConflicts()
                            }
                            app.pushSchedule.pushSyncPreferences()
                        }
                }

                toggle("sync_content_assignment_reminders", isOn: $syncAssignmentReminders)
                    .disabled(because: cloudSyncEnabled ? nil : SettingsGate.tigerSync.reasonKey)
                    .onChange(of: syncAssignmentReminders) { old, new in
                        app.pushSchedule.pushSyncPreferences()
                        app.notificationSettings.deviceSwitchChanged(
                            .assignments, old: old, new: new, for: app.authService.session.currentSignIn
                        )
                    }
            }

            Section {
                toggle("sync_content_live_activity", isOn: $syncLiveActivity)
                    .disabled(because: cloudSyncEnabled ? nil : SettingsGate.tigerSync.reasonKey)
                    .onChange(of: syncLiveActivity) { old, new in
                        app.pushSchedule.pushSyncPreferences()
                        app.notificationSettings.deviceSwitchChanged(
                            .liveActivity, old: old, new: new, for: app.authService.session.currentSignIn
                        )
                    }
            }

            if cloudSyncEnabled {
                Section {
                    toggle("sync_content_class_table_all", isOn: syncOff.binding(.courses, $syncCourses, for: signIn) {
                        syncCourseColors = app.edits.syncsCourseColors(coursesNowOn: false)
                        readPenPals(after: app.pushSchedule.pushSyncPreferences(), for: signIn)
                    })
                        .onChange(of: syncCourses) { old, new in
                            if new && !old {
                                app.conflicts.markCategoryReenabled(.courses)
                                app.conflicts.checkPendingConflicts()
                            }
                            syncCourseColors = app.edits.syncsCourseColors(coursesNowOn: new)
                            let sent = app.pushSchedule.pushSyncPreferences()
                            if new && !old { readPenPals(after: sent, for: signIn) }
                        }

                    toggle("cloud_sync_course_colours", isOn: $syncCourseColors)
                        .disabled(!syncCourses)
                        .onChange(of: syncCourseColors) { old, new in
                            if new && !old {
                                app.conflicts.markCategoryReenabled(.courseColors)
                                app.conflicts.checkPendingConflicts()
                            }
                            app.pushSchedule.pushSyncPreferences()
                        }

                    toggle("cloud_sync_custom_course_names", isOn: $syncCourseNames)
                        .onChange(of: syncCourseNames) { old, new in
                            if new && !old {
                                app.conflicts.markCategoryReenabled(.courseNames)
                                app.conflicts.checkPendingConflicts()
                            }
                            app.pushSchedule.pushSyncPreferences()
                        }
                }
            }
        }
        .disabled(syncOff.isSending)
        .navigationTitle(String(localized: "sync_content_nav_label"))
        .toastHost()
        .reenableConflictAlert()
        .syncOffQuestion(syncOff) {
            syncOff.turnOff($0, send: app.pushSchedule.confirmOff)
        }
    }

    private func toggle(_ titleKey: LocalizedStringResource, isOn: Binding<Bool>) -> some View {
        let title = String(localized: titleKey)
        return Toggle(title, isOn: isOn).settingsItem(title)
    }
}
