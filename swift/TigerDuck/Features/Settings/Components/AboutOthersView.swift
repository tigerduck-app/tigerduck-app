import SwiftUI

struct AboutOthersView: View {
    @Environment(\.openURL) private var openURL

    private static let feedbackURL = AppURLs.issues
    private static let privacyURL = AppURLs.privacyPolicy
    private static let deleteAccountURL = AppURLs.deleteAccount

    var body: some View {
        List {
            Section {
                Button {
                    openURL(AppURLs.serverStatus)
                } label: {
                    linkLabel(SettingsRow.serverStatus.titleKey)
                }
                .settingsRow(.serverStatus)
                Button {
                    openURL(Self.feedbackURL)
                } label: {
                    linkLabel(SettingsRow.feedback.titleKey)
                }
                .settingsRow(.feedback)
                Button {
                    openURL(Self.privacyURL)
                } label: {
                    linkLabel(SettingsRow.privacyPolicy.titleKey)
                }
                .settingsRow(.privacyPolicy)
                Button {
                    openURL(Self.deleteAccountURL)
                } label: {
                    linkLabel(SettingsRow.deleteAccount.titleKey)
                }
                .settingsRow(.deleteAccount)
                NavigationLink(SettingsRow.licenses.label) {
                    OpenSourceLicensesView()
                }
                .settingsRow(.licenses)
                NavigationLink(SettingsRow.sourceCode.label) {
                    SourceCodePickerView()
                }
                .settingsRow(.sourceCode)
            }
        }
    }

    /// A row that leaves this page: tinted, with the same trailing glyph
    /// `SettingsAboutSection` puts on Official website.
    ///
    /// Not `.foregroundStyle(.primary)`, which renders a Button's label as
    /// ordinary settings text, so nothing would mark the row as tappable or as
    /// a web link.
    private func linkLabel(_ key: LocalizedStringResource) -> some View {
        HStack {
            Text(String(localized: key))
                .foregroundStyle(.tint)
            Spacer()
            Image(systemName: "arrow.up.right.square")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
