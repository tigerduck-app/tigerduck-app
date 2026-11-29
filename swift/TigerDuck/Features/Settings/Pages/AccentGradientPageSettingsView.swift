import SwiftUI
import TigerDuckCore

struct AccentGradientPageSettingsView: View {
    @Environment(AppPreferences.self) private var preferences
    @Environment(\.settingsState) private var state

    var body: some View {
        @Bindable var preferences = preferences
        List {
            Section {
                Toggle(SettingsRow.accentGradientOnWidgets.label, isOn: $preferences.accentGradientOnWidgets)
                    .settingsRow(.accentGradientOnWidgets)
                if SettingsRow.accentGradientOnWatch.isShown(in: state) {
                    Toggle(SettingsRow.accentGradientOnWatch.label, isOn: $preferences.accentGradientOnWatch)
                        .settingsRow(.accentGradientOnWatch)
                }
                Toggle(SettingsRow.accentGradientOnLiveActivities.label, isOn: $preferences.accentGradientOnLiveActivities)
                    .settingsRow(.accentGradientOnLiveActivities)
            }
            .disabled(!preferences.accent.isGradient)
        }
    }
}
