#if os(macOS)
import SwiftUI

struct MacAccountSettingsView: View {
    @Environment(AppEnvironment.self) private var app
    @State private var showSignIn = false
    @State private var signOut: SignOutQuestion?

    var body: some View {
        Form {
            Section(String(localized: "desktop_settings_section_ntust")) {
                if app.authService.hasStoredCredentials {
                    HStack {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                        Text(String(localized: "desktop_settings_signed_in_ntust"))
                    }
                    Button(role: .destructive) {
                        Task {
                            let unsynced = await app.signOutCheck.deletesUnsyncedData()
                            guard app.authService.hasStoredCredentials else { return }
                            ImportedClassTableStore.shared.requestSignOut(
                                unsyncedData: unsynced,
                                confirm: { lines in
                                    signOut = SignOutQuestion(title: String(localized: "action_sign_out"), lines: lines) {
                                        SignOutPlan.school(app).run()
                                    }
                                },
                                signOut: { SignOutPlan.school(app).run() }
                            )
                        }
                    } label: {
                        Label(String(localized: "action_sign_out"), systemImage: "rectangle.portrait.and.arrow.right")
                    }
                } else {
                    Text(String(localized: "common_not_signed_in"))
                        .foregroundStyle(.secondary)
                    Button {
                        showSignIn = true
                    } label: {
                        Label(String(localized: "action_sign_in"), systemImage: "person.badge.key.fill")
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding(20)
        .signOutAlert($signOut)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $showSignIn) {
            MacLoginView(showsSkipButton: false)
                .frame(minWidth: 460, idealWidth: 520, minHeight: 520, idealHeight: 560)
                .onChange(of: app.authService.hasStoredCredentials) { _, signedIn in
                    if signedIn { showSignIn = false }
                }
        }
    }
}

#endif
