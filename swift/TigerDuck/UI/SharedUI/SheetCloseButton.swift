import SwiftUI

/// Closes a sheet that draws its own header; one with a navigation bar has a Close in the bar.
struct SheetCloseButton: View {
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 30
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if #available(iOS 26, macOS 26, *) {
            button {
                Image(systemName: "xmark")
                    .font(.system(size: 20, weight: .medium))
                    .frame(width: 44, height: 44)
                    .contentShape(.circle)
            }
            .glassEffect(.regular.interactive(), in: .circle)
        } else {
            button {
                Image(systemName: "xmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.textSecondary)
                    .frame(width: size, height: size)
                    .background(Circle().fill(Color.textPrimary.opacity(0.12)))
                    .contentShape(TouchArea())
            }
        }
    }

    private func button(@ViewBuilder label: () -> some View) -> some View {
        Button(action: { dismiss() }, label: label)
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "action_close"))
    }
}
