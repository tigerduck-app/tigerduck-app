import SwiftUI

struct SignOutQuestion {
    let title: String
    var lines: [String] = []
    let signOut: @MainActor () -> Void

    static func library(_ library: LibraryAccountStatus) -> SignOutQuestion {
        SignOutQuestion(title: String(localized: "settings_library_sign_out")) { library.logout() }
    }
}

extension View {
    func signOutAlert(_ question: Binding<SignOutQuestion?>) -> some View {
        alert(
            question.wrappedValue?.title ?? "",
            isPresented: Binding(get: { question.wrappedValue != nil }, set: { if !$0 { question.wrappedValue = nil } }),
            presenting: question.wrappedValue
        ) { asked in
            Button(String(localized: "action_sign_out"), role: .destructive, action: asked.signOut)
            Button(String(localized: "action_cancel"), role: .cancel) {}
        } message: { asked in
            if !asked.lines.isEmpty { Text(asked.lines.joined(separator: "\n")) }
        }
    }
}
