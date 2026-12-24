import SwiftUI

struct EmptyStateView: View {
    let icon: String
    let title: String
    var message: String? = nil
    /// For a card or a part of a page, where the whole page's size is too much.
    var isCompact = false

    @ScaledMetric(relativeTo: .largeTitle) private var heroIconSize: CGFloat = 48
    @ScaledMetric(relativeTo: .largeTitle) private var compactIconSize: CGFloat = 34

    var body: some View {
        VStack(spacing: TigerDuckTheme.Spacing.md) {
            Image(systemName: icon)
                .font(.system(size: isCompact ? compactIconSize : heroIconSize))
                .foregroundStyle(Color.textSecondary)
                .accessibilityHidden(true)
            Text(title)
                .font(TigerDuckTheme.Typography.headline)
                .foregroundStyle(Color.textPrimary)
                .multilineTextAlignment(.center)
            if let message {
                Text(message)
                    .font(TigerDuckTheme.Typography.body)
                    .foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: isCompact ? nil : .infinity)
        .padding()
    }
}
