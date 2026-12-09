import SwiftUI

struct ClassTablePageSettingsView: View {
    @Environment(AppPreferences.self) private var preferences
    @Environment(\.settingsState) private var state
    @State private var canExport = false

    var body: some View {
        List {
            if SettingsRow.classTableList.isShown(in: state) || SettingsRow.classTableExport.isShown(in: state) {
                Section {
                    if SettingsRow.classTableList.isShown(in: state) {
                        NavigationLink(SettingsRow.classTableList.label) {
                            AppDestination { app in
                                ClassTableListView(
                                    store: .shared,
                                    userName: ClassTableSwitcherEntry.userName(studentId: app.authService.storedStudentId)
                                )
                            }
                        }
                        .settingsRow(.classTableList)
                    }
                    if SettingsRow.classTableExport.isShown(in: state) {
                        NavigationLink(SettingsRow.classTableExport.label) {
                            AppDestination { ClassTableExportPage(studentId: $0.authService.storedStudentId) }
                        }
                        .settingsRow(.classTableExport)
                        .disabled(!canExport)
                        .onAppear { canExport = !ClassTableExportPage.terms().isEmpty }
                    }
                }
            }
            Section {
                ClassTableDisplayToggles(preferences: preferences)
            }
            Section {
                NavigationLink {
                    SettingsDestination.courseNameSize.view
                } label: {
                    LabeledContent(SettingsRow.courseNameSize.label) {
                        // Locale-aware decimal separator: en "1.20×", de "1,20×".
                        Text(CourseCardFontScale
                            .normalize(preferences.courseCardFontScale)
                            .formatted(.number.precision(.fractionLength(2))) + "×")
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                }
                .settingsRow(.courseNameSize)
            } footer: {
                Text(String(localized: "settings_font_size_summary"))
            }
            if SettingsRow.englishCourseNames.isShown(in: state) {
                CourseAbbreviationSection(preferences: preferences)
            }
            Section {
                ReassignCourseColorsButton()
            }
        }
    }
}
