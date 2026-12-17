import SwiftUI

struct UnreadFilterButton<Icon: View>: View {
    @Binding var unreadOnly: Bool
    let accessibilityLabel: String
    let markAllReadTitle: String
    /// Nil while nothing shown is unread.
    let markAllRead: (() -> Void)?
    @ViewBuilder let icon: (_ systemName: String) -> Icon

    var body: some View {
        Menu {
            Button(markAllReadTitle, systemImage: "checkmark.circle") { markAllRead?() }
                .disabled(markAllRead == nil)
        } label: {
            icon(unreadOnly ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        } primaryAction: {
            unreadOnly.toggle()
        }
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(unreadOnly ? .isSelected : [])
        .accessibilityActions {
            if let markAllRead { Button(markAllReadTitle, action: markAllRead) }
        }
    }
}

#if os(iOS)
struct HeaderUnreadFilter: View {
    @Binding var unreadOnly: Bool
    let accessibilityLabel: String
    let markAllReadTitle: String
    let markAllRead: (() -> Void)?

    var body: some View {
        UnreadFilterButton(
            unreadOnly: $unreadOnly, accessibilityLabel: accessibilityLabel,
            markAllReadTitle: markAllReadTitle, markAllRead: markAllRead
        ) {
            Image(systemName: $0)
                .font(.body)
                .symbolRenderingMode(.hierarchical)
                .headerControlLabel()
        }
        .buttonStyle(.borderless)
        .headerCircle()
    }
}
#endif
