import SwiftUI

/// Something a page has to say about itself, in place at its top, with at most one action.
struct WarningBanner: View {
    var title: String? = nil
    let message: String
    var systemImage = "exclamationmark.triangle.fill"
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    var onDismiss: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: TigerDuckTheme.Spacing.sm) {
            Image(systemName: systemImage)
                .foregroundStyle(Color.schoolOrange)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    if let title {
                        Text(title)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.textPrimary)
                    }
                    Text(message)
                        .font(TigerDuckTheme.Typography.caption)
                        .foregroundStyle(title == nil ? Color.textPrimary : Color.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                if let actionTitle, let action {
                    Button(action: action) { Text(actionTitle).contentShape(TouchArea()) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
            Spacer(minLength: 0)
            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.textSecondary)
                        .contentShape(TouchArea())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "action_close"))
            }
        }
        .cardPadding()
        .presetCard()
    }
}
