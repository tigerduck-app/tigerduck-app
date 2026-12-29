#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
struct ContextMenuItemTests {
    private static func row(_ title: String, destructive: Bool = false) -> ContextMenuRow {
        ContextMenuRow(title, systemImage: "pencil", isDestructive: destructive) {}
    }

    @Test("VoiceOver lists the rows in menu order, with a titled group's title")
    func accessibilityRows() {
        let sections = [
            ContextMenuSection("Calculus", rows: [Self.row("Rename"), Self.row("Delete", destructive: true)]),
            ContextMenuSection(rows: [Self.row("Recolor")]),
        ]

        #expect(sections.accessibilityRows.map(\.name) == ["Calculus, Rename", "Calculus, Delete", "Recolor"])
    }

    @Test("each group becomes an inline menu, titled when the group is, so groups are split by dividers")
    func menuGroups() throws {
        let menu = ContextMenuHost.menu([
            ContextMenuSection(rows: [Self.row("Rename")]),
            ContextMenuSection("Calculus", rows: [Self.row("Delete", destructive: true)]),
        ])

        let groups = try menu.children.map { try #require($0 as? UIMenu) }
        #expect(groups.map(\.title) == ["", "Calculus"])
        #expect(groups.allSatisfy { $0.options.contains(.displayInline) })
        let delete = try #require(groups[1].children.first as? UIAction)
        #expect(delete.title == "Delete")
        #expect(delete.attributes.contains(.destructive))
    }

    @Test("an icon row's group asks for the small size, which lies side by side")
    func iconRow() throws {
        let menu = ContextMenuHost.menu([
            ContextMenuSection(isIconRow: true, rows: [Self.row("Reply"), Self.row("Forward")]),
            ContextMenuSection(rows: [Self.row("Rename")]),
        ])
        #expect(menu.children.map { ($0 as? UIMenu)?.preferredElementSize == .small } == [true, false])
    }

    @Test("a color dot keeps its own color in the menu")
    func colorDot() throws {
        let menu = ContextMenuHost.menu([
            ContextMenuSection(rows: [ContextMenuRow("Pick color", icon: .dot(.red)) {}]),
        ])

        let row = try #require((menu.children.first as? UIMenu)?.children.first as? UIAction)
        #expect(row.image?.renderingMode == .alwaysOriginal)
    }

    @Test("no rows, no menu")
    func noRows() {
        #expect(![ContextMenuSection(rows: [])].hasRows)
    }
}
#endif
