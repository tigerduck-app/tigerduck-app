import Defaults
import SwiftUI

struct MoodlePageSettingsView: View {
    @Environment(\.settingsState) private var state
    @Default(.moodleOpenTarget) private var openTarget
    @Default(.pinMyselfInCourseMembers) private var pinsMyself
    @Default(.guessDepartmentsInCourseMembers) private var guessesDepartments

    var body: some View {
        List {
            if SettingsRow.moodleOpenIn.isShown(in: state) {
                Section {
                    Picker(SettingsRow.moodleOpenIn.label, selection: $openTarget) {
                        Text(String(localized: "settings_moodle_open_in_app")).tag(MoodleOpenTarget.app)
                        Text(String(localized: "settings_browser_in_app")).tag(MoodleOpenTarget.browser)
                    }
                    .pickerStyle(.menu)
                    .settingsRow(.moodleOpenIn)
                }
            }
            Section {
                Toggle(SettingsRow.pinMyself.label, isOn: $pinsMyself)
                    .settingsRow(.pinMyself)
                Toggle(SettingsRow.guessDepartments.label, isOn: $guessesDepartments)
                    .settingsRow(.guessDepartments)
            }
            StorageKindSection(row: .moodleStorage)
        }
    }
}
