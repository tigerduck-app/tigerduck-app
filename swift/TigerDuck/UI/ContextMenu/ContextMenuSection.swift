import SwiftUI

/// A group of a context menu's rows. Groups are split by dividers; a titled group shows its title
/// above its rows.
struct ContextMenuSection {
    let title: String?
    /// Up to four rows side by side as icons, on iOS.
    let isIconRow: Bool
    let rows: [ContextMenuRow]

    init(_ title: String? = nil, isIconRow: Bool = false, rows: [ContextMenuRow]) {
        self.title = title
        self.isIconRow = isIconRow
        self.rows = rows
    }
}

/// A page shown above the menu in place of the pressed view, on iOS. A tap on it runs `open`.
struct ContextMenuPeek {
    let page: () -> AnyView
    let open: () -> Void

    init(@ViewBuilder page: @escaping () -> some View, open: @escaping () -> Void) {
        self.page = { AnyView(page()) }
        self.open = open
    }
}

struct ContextMenuRow {
    enum Icon {
        case symbol(String)
        case dot(Color)
    }

    let title: String
    let icon: Icon
    let isDestructive: Bool
    let perform: () -> Void

    init(_ title: String, icon: Icon, isDestructive: Bool = false, perform: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.isDestructive = isDestructive
        self.perform = perform
    }

    init(_ title: String, systemImage: String, isDestructive: Bool = false, perform: @escaping () -> Void) {
        self.init(title, icon: .symbol(systemImage), isDestructive: isDestructive, perform: perform)
    }
}

extension [ContextMenuSection] {
    var hasRows: Bool { contains { !$0.rows.isEmpty } }

    /// The rows as VoiceOver lists them, in menu order. A row of a titled group carries the group's
    /// title too, since two courses' groups hold rows of the same titles.
    var accessibilityRows: [(name: String, row: ContextMenuRow)] {
        flatMap { section in
            section.rows.map { row in (section.title.map { "\($0), \(row.title)" } ?? row.title, row) }
        }
    }
}
