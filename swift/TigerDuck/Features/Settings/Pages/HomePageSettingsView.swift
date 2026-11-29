import SwiftUI

struct HomePageSettingsView: View {
    @Environment(AppPreferences.self) private var preferences

    var body: some View {
        List {
            Section {
                HomeDisplayToggles(preferences: preferences)
            }
        }
    }
}
