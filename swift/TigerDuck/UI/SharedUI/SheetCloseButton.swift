import SwiftUI

/// Closes a sheet that draws its own header; one with a navigation bar has a Close in the bar.
struct SheetCloseButton: View {
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 30
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button { dismiss() } label: {
            Image(systemName: "xmark")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.textSecondary)
                .frame(width: size, height: size)
                .background(Circle().fill(Color.textPrimary.opacity(0.12)))
                .contentShape(TouchArea())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "action_close"))
    }
}
