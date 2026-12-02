import SwiftUI

extension View {
    /// The view's long-press or right-click menu. Use this instead of SwiftUI's `contextMenu`:
    /// on iOS that one shares one interaction per hosting view, and a view whose menu was shown
    /// before pushes its changed rows into whichever menu is open (docs/decisions/0032-app-context-menu.md).
    func appContextMenu(
        isEnabled: Bool = true,
        preview shape: some Shape = RoundedRectangle(cornerRadius: TigerDuckTheme.CornerRadius.sm),
        _ sections: () -> [ContextMenuSection]
    ) -> some View {
        modifier(AppContextMenu(sections: isEnabled ? sections() : [], shape: AnyShape(shape)))
    }
}

private struct AppContextMenu: ViewModifier {
    let sections: [ContextMenuSection]
    let shape: AnyShape

    func body(content: Content) -> some View {
        menu(on: content)
            .accessibilityActions {
                ForEach(Array(sections.accessibilityRows.enumerated()), id: \.offset) { _, item in
                    Button(item.name, action: item.row.perform)
                }
            }
    }

    #if os(iOS)
    private func menu(on content: Content) -> some View {
        content.background {
            ContextMenuAnchor(sections: sections, shape: shape).accessibilityHidden(true)
        }
    }
    #else
    /// AppKit builds the menu afresh on every right-click, so SwiftUI's menu is safe here.
    private func menu(on content: Content) -> some View {
        content.contextMenu {
            ForEach(Array(sections.enumerated()), id: \.offset) { index, section in
                if index > 0 { Divider() }
                Section(section.title ?? "") {
                    ForEach(Array(section.rows.enumerated()), id: \.offset) { _, row in MenuRow(row: row) }
                }
            }
        }
    }
    #endif
}

#if os(macOS)
private struct MenuRow: View {
    let row: ContextMenuRow

    var body: some View {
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
#endif
