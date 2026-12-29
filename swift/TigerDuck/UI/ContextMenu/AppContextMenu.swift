import SwiftUI

extension EnvironmentValues {
    /// Off in a view made into a picture: `ImageRenderer` draws a placeholder where a UIKit view is,
    /// such as the one behind a view with a menu.
    @Entry var hasContextMenus = true
}

extension View {
    /// The view's long-press or right-click menu. Use this instead of SwiftUI's `contextMenu`:
    /// on iOS that one shares one interaction per hosting view, and a view whose menu was shown
    /// before pushes its changed rows into whichever menu is open (docs/decisions/0032-app-context-menu.md).
    func appContextMenu(
        isEnabled: Bool = true,
        preview shape: some Shape = RoundedRectangle(cornerRadius: TigerDuckTheme.CornerRadius.sm),
        peek: ContextMenuPeek? = nil,
        _ sections: () -> [ContextMenuSection]
    ) -> some View {
        modifier(AppContextMenu(sections: isEnabled ? sections() : [], shape: AnyShape(shape), peek: peek))
    }
}

private struct AppContextMenu: ViewModifier {
    let sections: [ContextMenuSection]
    let shape: AnyShape
    let peek: ContextMenuPeek?

    #if os(iOS)
    @Environment(\.hasContextMenus) private var hasContextMenus
    @State private var isLifted = false

    /// The menu lifts a still image of the view, so the view itself steps aside meanwhile.
    func body(content: Content) -> some View {
        content
            .opacity(isLifted ? 0 : 1)
            .background {
                if hasContextMenus {
                    ContextMenuAnchor(sections: sections, shape: shape, peek: peek) { isLifted = $0 }.accessibilityHidden(true)
                }
            }
            .accessibilityActions {
                ForEach(Array(sections.accessibilityRows.enumerated()), id: \.offset) { _, item in
                    Button(item.name, action: item.row.perform)
                }
            }
    }
    #else
    /// AppKit builds the menu afresh on every right-click, so SwiftUI's menu is safe here, and
    /// VoiceOver reaches it as the view's menu.
    @ViewBuilder
    func body(content: Content) -> some View {
        if sections.hasRows {
            content.contextMenu {
                ForEach(Array(sections.enumerated()), id: \.offset) { index, section in
                    if index > 0 { Divider() }
                    if let title = section.title {
                        Section(title) { MenuRows(rows: section.rows) }
                    } else {
                        MenuRows(rows: section.rows)
                    }
                }
            }
        } else {
            content
        }
    }
    #endif
}

#if os(macOS)
private struct MenuRows: View {
    let rows: [ContextMenuRow]

    var body: some View {
        ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
            Button(role: row.isDestructive ? .destructive : nil, action: row.perform) {
                switch row.icon {
                case let .symbol(name):
                    Label(row.title, systemImage: name)
                case let .dot(color):
                    Label { Text(row.title) } icon: { Image(systemName: "circle.fill").foregroundStyle(color) }
                }
            }
        }
    }
}
#endif
