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
struct TitleBarUnreadFilter: View {
    @Binding var unreadOnly: Bool
    let accessibilityLabel: String
    let markAllReadTitle: String
    let markAllRead: (() -> Void)?
    private static let width: CGFloat = 44

    var body: some View {
        let filter = UnreadFilterButton(
            unreadOnly: $unreadOnly, accessibilityLabel: accessibilityLabel,
            markAllReadTitle: markAllReadTitle, markAllRead: markAllRead
        ) {
            Image(systemName: $0)
                .font(.body)
                .symbolRenderingMode(.hierarchical)
                .frame(width: Self.width, height: HeaderMenuButton<EmptyView>.height)
                .contentShape(.rect)
        }
        // A title bar is often a List row, where the default style gives the whole row one tap
        // target and drops the tint. `MailFolderChipBar` and `SyncStatusDot` take `.plain` there.
        .buttonStyle(.borderless)
        if #available(iOS 26, *) {
            filter.glassEffect(.regular.interactive(), in: .capsule)
        } else {
            filter.background(Capsule().fill(Color(uiColor: .secondarySystemFill)))
        }
    }
}
#endif
