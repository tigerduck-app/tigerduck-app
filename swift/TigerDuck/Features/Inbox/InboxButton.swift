import SwiftUI

struct InboxButton: View {
    let hasUnread: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "bell")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .overlay(alignment: .topTrailing) {
                    if hasUnread {
                        UnreadDot(size: 8, style: AnyShapeStyle(Color.badgeRed)).offset(x: 2, y: -2)
                    }
                }
                .headerControlLabel()
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text("inbox_title"))
        .accessibilityValue(hasUnread ? Text("inbox_unread_label") : Text(verbatim: ""))
        .headerCircle()
    }
}
