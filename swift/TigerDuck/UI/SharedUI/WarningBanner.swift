import SwiftUI

/// Something a page has to say about itself, in place at its top, with at most one action.
struct WarningBanner: View {
    var title: String? = nil
    let message: String
    var systemImage = "exclamationmark.triangle.fill"
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    var onDismiss: (() -> Void)? = nil

    @ScaledMetric(relativeTo: .subheadline) private var narrowestText: CGFloat = 120

    var body: some View {
        HStack(spacing: TigerDuckTheme.Spacing.md) {
            Image(systemName: systemImage)
                .foregroundStyle(Color.schoolOrange)
                .accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: TigerDuckTheme.Spacing.md) {
                    text
                    button
                }
                VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.sm) {
                    text
                    button
                }
            }
            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.textSecondary)
                        .frame(minWidth: TouchArea().width - 2 * TigerDuckTheme.Spacing.md, alignment: .trailing)
                        .contentShape(TouchArea())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "action_close"))
            }
        }
        .cardPadding()
        .presetCard()
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let title {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.textPrimary)
            }
            Text(message)
                .font(title == nil ? .subheadline : .footnote)
                .foregroundStyle(title == nil ? Color.textPrimary : Color.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(idealWidth: narrowestText, maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var button: some View {
        if let actionTitle, let action {
            Button(action: action) { Text(actionTitle).contentShape(TouchArea()) }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
    }
}
