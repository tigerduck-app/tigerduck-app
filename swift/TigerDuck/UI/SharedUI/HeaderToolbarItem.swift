#if os(iOS)
import SwiftUI

/// A trailing bar item for a page heading's controls, which draw their own backing at the header
/// controls' size (`HeaderMenuButton.height`). iOS 26's shared glass is larger, spans neighbouring
/// items, and stays while a `SyncStatusDot` fades on idle, leaving an empty pill.
struct HeaderToolbarItem<Content: View>: ToolbarContent {
    @ViewBuilder let content: () -> Content

    var body: some ToolbarContent {
        if #available(iOS 26, *) {
            ToolbarItem(placement: .topBarTrailing, content: content).sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarTrailing, content: content)
        }
    }
}

struct OpenInBrowserMenu: View {
    let url: URL
    @Environment(\.openURL) private var openURL

    var body: some View {
        HeaderMenuButton {
            Button { openURL(url) } label: {
                Label(String(localized: "action_open_in_browser"), systemImage: "safari")
            }
        }
    }
}
#endif
