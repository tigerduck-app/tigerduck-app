import SwiftUI

struct LoadFailureView: View {
    let title: String
    var message: String? = nil
    var isOffline = false
    var countsRetry = true
    let onRetry: () -> Void
    @ScaledMetric(relativeTo: .largeTitle) private var heroIconSize: CGFloat = 36

    var body: some View {
        VStack(spacing: TigerDuckTheme.Spacing.sm) {
            Image(systemName: isOffline ? "wifi.slash" : "exclamationmark.triangle")
                .font(.system(size: heroIconSize))
                .foregroundStyle(Color.schoolOrange)
                .accessibilityHidden(true)
            Text(title)
                .font(TigerDuckTheme.Typography.headline)
                .foregroundStyle(Color.textPrimary)
                .multilineTextAlignment(.center)
            if let message {
                Text(message)
                    .font(TigerDuckTheme.Typography.caption)
                    .foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center)
            }
            Group {
                if countsRetry {
                    RetryButton(action: onRetry)
                } else {
                    Button(String(localized: "action_retry"), action: onRetry)
                }
            }
            .buttonStyle(.bordered)
        }
        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}
