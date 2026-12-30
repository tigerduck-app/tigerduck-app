import SwiftUI

struct InboxButton: View {
    let hasUnread: Bool
    let action: () -> Void

    var body: some View {
        HeaderIconButton(symbol: "bell", labelKey: "inbox_title", hasDot: hasUnread, action: action)
            .accessibilityValue(hasUnread ? Text("inbox_unread_label") : Text(verbatim: ""))
    }
}
