import SwiftUI

private struct UpdateRequired: ViewModifier {
    @Environment(\.openURL) private var openURL
    @Environment(AppEnvironment.self) private var app
    @State private var acknowledged = false

    func body(content: Content) -> some View {
        if app.versionGate.blocksApp, !hasUnsentMail {
            screen
        } else {
            content.alert(
                String(localized: "update_required_title"),
                isPresented: Binding(
                    get: { app.versionGate.isRetired && !app.versionGate.blocksApp && !acknowledged },
                    set: { presented in
                        if !presented { acknowledged = true }
                    }
                )
            ) {
                updateButton
                Button(String(localized: "action_got_it"), role: .cancel) {}
            } message: {
                Text(String(localized: "update_required_message"))
            }
        }
    }

    /// The screen would take a mail being written with it, so it waits until the mail is closed. No
    /// request leaves the app meanwhile.
    private var hasUnsentMail: Bool {
        #if os(iOS)
        MailSendHold.shared.hasUnsentMail
        #else
        false
        #endif
    }

    private var screen: some View {
        GeometryReader { page in
            ScrollView {
                ContentUnavailableView {
                    Label(String(localized: "update_required_title"), systemImage: "arrow.down.app")
                } description: {
                    Text(String(localized: "update_required_blocked_message"))
                } actions: {
                    updateButton.buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, minHeight: page.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color.backgroundPrimary)
    }

    private var updateButton: some View {
        Button(String(localized: "update_required_action")) {
            openURL(AppStoreLookup.storeLink(trackId: AppStoreLookup.appID))
        }
    }
}

extension View {
    /// Stands in for the whole app, its sheets included, so it goes outside the modifiers that
    /// present any.
    func replacedWhenUpdateRequired() -> some View {
        modifier(UpdateRequired())
    }
}
