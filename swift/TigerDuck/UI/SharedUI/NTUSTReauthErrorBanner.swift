import SwiftUI

struct NTUSTReauthErrorBanner: View {
    let message: String
    let onRetry: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        WarningBanner(
            title: String(localized: "common_auto_sign_in_failed"), message: message,
            actionTitle: String(localized: "action_sign_in_again"), action: onRetry, onDismiss: onDismiss
        )
        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
    }
}
