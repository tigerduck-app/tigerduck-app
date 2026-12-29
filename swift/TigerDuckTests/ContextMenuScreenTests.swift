#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct ContextMenuScreenTests {
    @Observable
    final class Taps {
        var counts: [String: Int] = [:]
    }

    private struct Block: View {
        let name: String
        let taps: Taps

        var body: some View {
            Text("Block \(name)")
                .frame(maxWidth: .infinity, minHeight: 90)
                .background(Color.blue.opacity(0.2), in: RoundedRectangle(cornerRadius: 8))
                .scrollSafeTapAction { taps.counts[name, default: 0] += 1 }
                .accessibilityLabel(Text("Block \(name)"))
                .appContextMenu {
                    [ContextMenuSection(rows: [ContextMenuRow("Rename \(name)", systemImage: "pencil") {}])]
                }
        }
    }

    private struct Page: View {
        let taps: Taps
        @State private var text = ""

        var body: some View {
            ScrollView {
                VStack(spacing: 40) {
                    Block(name: "A", taps: taps)
                    Block(name: "B", taps: taps)
                    TextField("Field", text: $text)
                        .frame(height: 60)
                        .appContextMenu {
                            [ContextMenuSection(rows: [ContextMenuRow("Field menu", systemImage: "pencil") {}])]
                        }
                    Color.clear.frame(height: 1600)
                }
                .padding(.horizontal, 20)
            }
            .padding(.top, 60)
        }
    }

    private struct ListPage: View {
        var body: some View {
            List(1...30, id: \.self) { index in
                Text("Row \(index)")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .appContextMenu {
                        [ContextMenuSection(rows: [ContextMenuRow("Open \(index)", systemImage: "doc") {}])]
                    }
            }
        }
    }

    private static func center(of label: String, in window: UIWindow) throws -> CGPoint {
        let frame = try #require(accessibilityElement(labeled: label, in: window)).accessibilityFrame
        return window.convert(CGPoint(x: frame.midX, y: frame.midY), from: window.screen.coordinateSpace)
    }

    private static func longPress(_ label: String, in window: UIWindow) async throws {
        try await fingerTap(at: center(of: label, in: window), in: window, holding: .milliseconds(1200))
    }

    private static func dismissMenu(in window: UIWindow, rows: [String]) async throws {
        try await window.tapBesideMenu()
        try await waitUntil(timeout: .seconds(5)) { Set(exposedAccessibilityLabels(in: window)).isDisjoint(with: rows) }
        try await Task.sleep(for: .milliseconds(600))
    }

    private static func show(_ view: some View) throws -> UIWindow {
        try ClubScreensTests.show(view, look: ClubScreensTests.looks[0], height: 812)
    }

    @Test("a long press opens the pressed view's menu, and a tap still runs its tap action")
    func ownMenuAndTap() async throws {
        try await withAccessibilityAutomation {
            let taps = Taps()
            let window = try Self.show(Page(taps: taps))
            defer { window.hideClosingMenus() }
            try await waitUntil { accessibilityElement(labeled: "Block B", in: window) != nil }
            try await Task.sleep(for: .milliseconds(400))

            try await Self.longPress("Block A", in: window)
            try await waitUntil(timeout: .seconds(5)) { exposedAccessibilityLabels(in: window).contains("Rename A") }
            try await Self.dismissMenu(in: window, rows: ["Rename A"])
            try await Self.longPress("Block B", in: window)
            try await waitUntil(timeout: .seconds(5)) { exposedAccessibilityLabels(in: window).contains("Rename B") }
            #expect(!exposedAccessibilityLabels(in: window).contains("Rename A"))
            try await Self.dismissMenu(in: window, rows: ["Rename B"])

            #expect(taps.counts.isEmpty)
            try await fingerTap(at: Self.center(of: "Block A", in: window), in: window)
            try await fingerTap(at: Self.center(of: "Block B", in: window), in: window)
            try await waitUntil(timeout: .seconds(5)) { taps.counts == ["A": 1, "B": 1] }
        }
    }

    @Test("a page whose menu was shown is freed once it is gone")
    func pageIsFreed() async throws {
        weak var page: UIView?
        try await withAccessibilityAutomation {
            let window = try Self.show(Page(taps: Taps()))
            try await waitUntil { accessibilityElement(labeled: "Block A", in: window) != nil }
            try await Task.sleep(for: .milliseconds(400))
            try await Self.longPress("Block A", in: window)
            try await waitUntil(timeout: .seconds(5)) { exposedAccessibilityLabels(in: window).contains("Rename A") }
            try await Self.dismissMenu(in: window, rows: ["Rename A"])

            page = window.rootViewController?.view
            window.rootViewController = nil
            window.isHidden = true
        }
        if #available(iOS 27, *) {
            // UIKit on iOS 27 keeps a page whose context menu was shown, SwiftUI's own menus included.
            await withKnownIssue(isIntermittent: true) {
                try await waitUntil(timeout: .seconds(5)) { page == nil }
            }
        } else {
            try await waitUntil(timeout: .seconds(5)) { page == nil }
        }
    }

    /// Draws at its own origin whatever rectangle it is given, as a conflict lane's shape does.
    private struct LaneLikeShape: Shape {
        func path(in rect: CGRect) -> Path { Path(CGRect(x: 0, y: 0, width: 120, height: 200)) }
    }

    @Test("a view cut off at the page's edge lifts in its own shape, moved with the crop")
    func clippedPreviewKeepsItsShape() async throws {
        let view = Color.blue.frame(width: 120, height: 200)
            .appContextMenu(preview: LaneLikeShape()) {
                [ContextMenuSection(rows: [ContextMenuRow("Rename", systemImage: "pencil") {}])]
            }
            .offset(y: -50)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .ignoresSafeArea()
        let window = try Self.show(view)
        defer { window.hideClosingMenus() }
        let page = try #require(window.rootViewController?.view)
        page.clipsToBounds = true
        try await waitUntil { page.interactions.contains { $0 is UIContextMenuInteraction } }
        let menus = try #require(page.interactions.compactMap { $0 as? UIContextMenuInteraction }.first)
        let delegate = try #require(menus.delegate)
        var configuration: UIContextMenuConfiguration?
        try await waitUntil {
            configuration = delegate.contextMenuInteraction(menus, configurationForMenuAtLocation: CGPoint(x: 60, y: 100))
            return configuration != nil
        }

        let opened = try #require(configuration)
        let preview = try #require(delegate.contextMenuInteraction?(
            menus, configuration: opened, highlightPreviewForItemWithIdentifier: "lift" as NSString
        ))

        let outline = try #require(preview.parameters.visiblePath).bounds
        #expect(outline.minY == -50)
        #expect(outline.size == CGSize(width: 120, height: 200))
    }

    @Test("the pressed view steps aside while its still image is lifted, and comes back when the menu ends")
    func liftedViewStepsAside() async throws {
        let view = Color.black.frame(width: 120, height: 200)
            .appContextMenu {
                [ContextMenuSection(rows: [ContextMenuRow("Rename", systemImage: "pencil") {}])]
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .ignoresSafeArea()
        let window = try Self.show(view)
        defer { window.hideClosingMenus() }
        let page = try #require(window.rootViewController?.view)
        try await waitUntil { page.interactions.contains { $0 is UIContextMenuInteraction } }
        let menus = try #require(page.interactions.compactMap { $0 as? UIContextMenuInteraction }.first)
        let delegate = try #require(menus.delegate)
        let inside = CGPoint(x: 60, y: 100)
        var configuration: UIContextMenuConfiguration?
        try await waitUntil {
            configuration = delegate.contextMenuInteraction(menus, configurationForMenuAtLocation: inside)
            return configuration != nil
        }
        let opened = try #require(configuration)
        let shown = { (window.picture().brightness(at: inside) ?? 1) < 0.2 }
        #expect(shown())

        _ = delegate.contextMenuInteraction?(menus, configuration: opened, highlightPreviewForItemWithIdentifier: "lift" as NSString)
        try await waitUntil(timeout: .seconds(3)) { !shown() }
        delegate.contextMenuInteraction?(menus, willEndFor: opened, animator: nil)
        try await waitUntil(timeout: .seconds(3)) { shown() }
    }

    private static func showLiftPage() async throws -> (UIWindow, ContextMenuHost) {
        let view = ScrollView {
            VStack(spacing: 0) {
                Color.black.frame(height: 200)
                    .appContextMenu {
                        [ContextMenuSection(rows: [ContextMenuRow("Rename", systemImage: "pencil") {}])]
                    }
                Color.clear.frame(height: 1600)
            }
        }
        .ignoresSafeArea()
        let window = try Self.show(view)
        let page = try #require(window.rootViewController?.view)
        try await waitUntil { page.interactions.contains { $0 is UIContextMenuInteraction } }
        let menus = try #require(page.interactions.compactMap { $0 as? UIContextMenuInteraction }.first)
        let host = try #require(menus.delegate as? ContextMenuHost)
        try await Task.sleep(for: .milliseconds(400))
        return (window, host)
    }

    @Test("a press let go once the view lifts, before its menu opens, shows the view again")
    func pressLetGoAfterTheLift() async throws {
        let (window, host) = try await Self.showLiftPage()
        defer { window.hideClosingMenus() }
        let point = CGPoint(x: 100, y: 100)
        let finger = try Finger(in: window)
        try finger.down(at: point)
        var lifted = false
        for _ in 0..<60 where !lifted {
            try await Task.sleep(for: .milliseconds(20))
            lifted = host.lifted != nil
        }
        try finger.up(at: point)
        #expect(lifted, "the press reached the lift")
        try await Task.sleep(for: .milliseconds(300))
        if exposedAccessibilityLabels(in: window).contains("Rename") {
            try await fingerTap(at: CGPoint(x: 8, y: 700), in: window)
        }
        try await waitUntil(timeout: .seconds(3)) { host.lifted == nil }
    }

    @Test("a press that turns into a scroll shows the view again")
    func pressThenScrollLeavesTheViewShown() async throws {
        let (window, host) = try await Self.showLiftPage()
        defer { window.hideClosingMenus() }
        let start = CGPoint(x: 100, y: 150)
        let end = CGPoint(x: 100, y: 20)
        let finger = try Finger(in: window)
        try finger.down(at: start)
        try await Task.sleep(for: .milliseconds(250))
        let late = try await finger.slide(from: start, to: end, steps: 12, pause: .milliseconds(25), even: true)
        try finger.up(at: end, time: mach_absolute_time() - late)
        try await Task.sleep(for: .seconds(1))
        #expect(!exposedAccessibilityLabels(in: window).contains("Rename"))
        try await waitUntil(timeout: .seconds(3)) { host.lifted == nil }
    }

    @Test("VoiceOver offers the menu's rows as actions")
    func accessibilityActions() async throws {
        try await withAccessibilityAutomation {
            let window = try Self.show(Page(taps: Taps()))
            defer { window.hideClosingMenus() }
            try await waitUntil { accessibilityElement(labeled: "Block A", in: window) != nil }

            let block = try #require(accessibilityElement(labeled: "Block A", in: window))
            #expect(block.accessibilityCustomActions?.map(\.name) == ["Rename A"])
        }
    }

    @Test("a long press in a text field leaves the app's menu closed")
    func textField() async throws {
        try await withAccessibilityAutomation {
            let window = try Self.show(Page(taps: Taps()))
            defer { window.hideClosingMenus() }
            let field = try await waitForTextField(in: window)

            let point = field.convert(CGPoint(x: field.bounds.midX, y: field.bounds.midY), to: window)
            try await fingerTap(at: point, in: window, holding: .milliseconds(1200))
            try await Task.sleep(for: .seconds(1))

            #expect(!exposedAccessibilityLabels(in: window).contains("Field menu"))
            field.resignFirstResponder()
        }
    }

    @Test("a drag that starts on a block scrolls and opens no menu")
    func dragScrolls() async throws {
        try await withAccessibilityAutomation {
            let window = try Self.show(Page(taps: Taps()))
            defer { window.hideClosingMenus() }
            try await waitUntil { accessibilityElement(labeled: "Block B", in: window) != nil }
            try await Task.sleep(for: .milliseconds(400))

            let start = try Self.center(of: "Block B", in: window)
            try await fingerDrag(from: start, to: CGPoint(x: start.x, y: start.y - 200), over: .milliseconds(400), in: window)
            try await Task.sleep(for: .seconds(1))

            #expect(try Self.center(of: "Block B", in: window).y < start.y - 50)
            #expect(!exposedAccessibilityLabels(in: window).contains("Rename B"))
        }
    }

    @Test("a long press on a list row opens that row's menu")
    func listRow() async throws {
        try await withAccessibilityAutomation {
            let window = try Self.show(ListPage())
            defer { window.hideClosingMenus() }
            try await waitUntil { accessibilityElement(labeled: "Row 3", in: window) != nil }
            try await Task.sleep(for: .milliseconds(400))

            try await Self.longPress("Row 3", in: window)
            try await waitUntil(timeout: .seconds(5)) { exposedAccessibilityLabels(in: window).contains("Open 3") }
            #expect(Set(exposedAccessibilityLabels(in: window)).isDisjoint(with: ["Open 2", "Open 4"]))
            try await Self.dismissMenu(in: window, rows: ["Open 3"])
        }
    }

    private struct PeekPage: View {
        var body: some View {
            Text("Mail")
                .frame(maxWidth: .infinity, minHeight: 90)
                .appContextMenu(peek: ContextMenuPeek { PeekContent() } open: {}) {
                    [ContextMenuSection(rows: [ContextMenuRow("Move", systemImage: "folder") {}])]
                }
                .environment(\.layoutDirection, .rightToLeft)
        }
    }

    private struct PeekContent: View {
        @Environment(\.layoutDirection) private var direction

        var body: some View { Text(direction == .rightToLeft ? "Peek with the page's environment" : "Peek") }
    }

    @Test("a press on a view with a peek shows its page above the menu, in the view's environment")
    func peek() async throws {
        try await withAccessibilityAutomation {
            let window = try Self.show(PeekPage())
            defer { window.hideClosingMenus() }
            try await waitUntil { accessibilityElement(labeled: "Mail", in: window) != nil }
            try await Task.sleep(for: .milliseconds(400))

            try await Self.longPress("Mail", in: window)
            let page = "Peek with the page's environment"
            try await waitUntil(timeout: .seconds(5)) { Set([page, "Move"]).isSubset(of: exposedAccessibilityLabels(in: window)) }
            try await Self.dismissMenu(in: window, rows: ["Move"])
        }
    }

    private func waitForTextField(in window: UIWindow) async throws -> UITextField {
        try await waitUntil { window.descendants(ofType: UITextField.self).first != nil }
        return try #require(window.descendants(ofType: UITextField.self).first)
    }
}
#endif
