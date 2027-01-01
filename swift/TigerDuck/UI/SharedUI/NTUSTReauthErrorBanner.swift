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

struct AutoSignInFailedBanner: View {
    @Environment(AppEnvironment.self) private var app

    var body: some View {
        if let message = app.authService.reauthErrorMessage {
            NTUSTReauthErrorBanner(
                message: message,
                onRetry: {
                    app.authService.clearReauthError()
                    app.router.presentNTUSTLogin()
                },
                onDismiss: { app.authService.clearReauthError() }
            )
        }
    }
}
