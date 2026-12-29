#if os(iOS)
import SwiftUI

struct MailLinkConfirmation: View {
    let target: MailLinkTarget
    let onOpen: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(String(format: String(localized: "school_mail_link_host"), target.href))
                        .foregroundStyle(target.issues.isEmpty ? Color.textPrimary : TigerDuckTheme.Tint.red)
                        .textSelection(.enabled)
                    ForEach(Array(target.issues.enumerated()), id: \.offset) { _, issue in
                        Label(Self.text(for: issue), systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(TigerDuckTheme.Tint.red)
                    }
                }
                if target.canOpen {
                    Section {
                        Button(String(localized: "school_mail_open"), action: onOpen)
                    }
                }
            }
            .navigationTitle(String(localized: "school_mail_link_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "action_cancel"), action: onCancel)
                }
            }
        }
        .presentationDetents([.medium])
    }

    static func text(for issue: MailLinkIssue) -> String {
        switch issue {
        case .mismatch(let shown, let real): String(format: String(localized: "school_mail_link_mismatch"), shown, real)
        case .punycode: String(localized: "school_mail_link_punycode")
        case .insecure: String(localized: "school_mail_link_insecure")
        }
    }
}
#endif
