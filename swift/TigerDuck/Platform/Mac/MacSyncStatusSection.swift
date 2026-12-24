#if os(macOS)
import SwiftUI

struct MacSyncStatusSection: View {
    let snapshot: PushDiagnostic?
    let signIn: SignIn
    let asksToSignInAgain: Bool
    let signInAgain: () -> Void

    var body: some View {
        Section(String(localized: "sync_status_nav_label")) {
            if let s = snapshot {
                syncStatusRow(
                    label: String(localized: "push_server_status_device_registration"),
                    ok: s.isRegistered(for: signIn),
                    okText: String(localized: "push_server_status_done"),
                    badText: String(localized: "push_server_pending_incomplete")
                )
                if asksToSignInAgain {
                    LabeledContent(String(localized: "common_auto_sign_in_failed")) {
                        Button(String(localized: "action_sign_in_again"), action: signInAgain)
                    }
                } else if let error = s.registration.lastError {
                    LabeledContent(String(localized: "push_server_latest_error")) {
                        Text(error).foregroundStyle(TigerDuckTheme.Tint.red).font(.caption)
                    }
                }
                LabeledContent(String(localized: "cloud_sync_device_id")) {
                    Text(s.uuid)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        }
    }

    @ViewBuilder
    private func syncStatusRow(label: String, ok: Bool, okText: String, badText: String) -> some View {
        LabeledContent(label) {
            HStack(spacing: 6) {
                Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(ok ? .green : .orange)
                Text(ok ? okText : badText)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
#endif
