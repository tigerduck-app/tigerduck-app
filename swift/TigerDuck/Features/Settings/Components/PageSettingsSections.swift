import SwiftUI

struct HomeDisplayToggles: View {
    @Bindable var preferences: AppPreferences

    var body: some View {
        #if os(iOS)
        Toggle(SettingsRow.invertSlider.label, isOn: $preferences.invertSliderDirection)
            .settingsRow(.invertSlider)
        Toggle(SettingsRow.showAssignmentScores.label, isOn: $preferences.showsAssignmentScores)
            .settingsRow(.showAssignmentScores)
        #endif
    }
}

struct ClassTableDisplayToggles: View {
    @Bindable var preferences: AppPreferences

    var body: some View {
        #if os(iOS)
        Toggle(SettingsRow.pinTodayCourses.label, isOn: binding(.pinToday))
            .settingsRow(.pinTodayCourses)
        Toggle(SettingsRow.markNow.label, isOn: $preferences.marksNowOnClassTable)
            .settingsRow(.markNow)
        #endif
        Toggle(SettingsRow.showClassroom.label, isOn: binding(.room))
            .settingsRow(.showClassroom)
        Toggle(SettingsRow.outlineRequiredCourses.label, isOn: binding(.outlineRequired))
            .settingsRow(.outlineRequiredCourses)
        Toggle(SettingsRow.showAllPeriods.label, isOn: binding(.allPeriods))
            .settingsRow(.showAllPeriods)
        Toggle(SettingsRow.showWithdrawnCourses.label, isOn: binding(.withdrawnCourses))
            .settingsRow(.showWithdrawnCourses)
    }

    private func binding(_ flag: ScheduleDisplay.Flag) -> Binding<Bool> {
        Binding(
            get: { ScheduleDisplay.shared.isOn(flag) },
            set: { ScheduleDisplay.shared.set(flag, $0, for: AccountSession.school.currentSignIn) }
        )
    }
}

struct CourseAbbreviationSection: View {
    @Bindable var preferences: AppPreferences

    var body: some View {
        Section(String(localized: "settings_section_abbreviation")) {
            Toggle(SettingsRow.englishCourseNames.label, isOn: $preferences.useEnglishCourseAbbreviation)
                .settingsRow(.englishCourseNames)
            Toggle(SettingsRow.englishClassroomNames.label, isOn: $preferences.useEnglishClassroomAbbreviation)
                .settingsRow(.englishClassroomNames)
            if preferences.useEnglishClassroomAbbreviation {
                Picker(SettingsRow.mandarinClassroomNames.label, selection: $preferences.classroomMandarinDisplay) {
                    Text(String(localized: "settings_classroom_mandarin_display_original")).tag("original")
                    Text(String(localized: "settings_classroom_mandarin_display_pinyin")).tag("pinyin")
                    Text(String(localized: "settings_classroom_mandarin_display_translated")).tag("translated")
                }
                // On iOS the Form default, `.menu`, sizes the row for one line and clips a label
                // that wraps; `.navigationLink` gives the row the label's height.
                #if os(iOS)
                .pickerStyle(.navigationLink)
                #else
                .pickerStyle(.menu)
                #endif
                .settingsRow(.mandarinClassroomNames)
            }
        }
    }
}

struct ReassignCourseColorsButton: View {
    @Environment(AppEnvironment.self) private var app: AppEnvironment?
    @State private var isConfirming = false

    var body: some View {
        Button {
            isConfirming = true
        } label: {
            Text(SettingsRow.reassignCourseColors.label)
                .foregroundStyle(.primary)
        }
        .settingsRow(.reassignCourseColors)
        .alert(String(localized: "settings_reset_course_colors_confirm_title"), isPresented: $isConfirming) {
            Button(String(localized: "action_reset"), role: .destructive) {
                guard let app else { return }
                app.edits.reassignAllCourseColors(for: app.authService.session.currentSignIn)
            }
            Button(String(localized: "action_cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "settings_reset_course_colors_confirm_message"))
        }
    }
}
