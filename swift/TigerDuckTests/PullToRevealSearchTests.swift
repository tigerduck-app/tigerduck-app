#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct PullToRevealSearchTests {
    enum Layout: CaseIterable {
        case list, shortList, scrollView, shortScrollView

        var rows: Int { self == .list || self == .scrollView ? 80 : 3 }
        var isList: Bool { self == .list || self == .shortList }
    }

    @MainActor
    @Observable
    final class Model {
        let search = SearchReveal()
        let pull = PullRefresh()
        var refreshes = 0
        var holdsRefresh = false
        var isActive = false
        var pinsHeader = false
        var rows: Int

        init(rows: Int) { self.rows = rows }

        func refresh() async {
            refreshes += 1
            while holdsRefresh { try? await Task.sleep(for: .milliseconds(10)) }
        }
    }

    private struct Page: View {
        @Bindable var model: Model
        let isList: Bool
        @State private var text = ""
        @FocusState private var isFocused: Bool

        var body: some View {
            Group {
                if isList {
                    List {
                        field.listRow(revealedBy: model.search)
                        if model.pinsHeader { Section { Text(verbatim: "first") } header: { Text(verbatim: "header") } }
                        ForEach(0..<model.rows, id: \.self) { Text(verbatim: "row \($0)") }
                    }
                    .listStyle(.plain)
                } else {
                    ScrollView {
                        field.padding(.top, 12).revealed(by: model.search)
                        ForEach(0..<model.rows, id: \.self) { Text(verbatim: "row \($0)").frame(height: 44) }
                    }
                }
            }
            .pullToRevealSearch(model.search, isActive: model.isActive)
            .pullToRefresh(model.pull) { await model.refresh() }
            .navigationTitle(Text(verbatim: "Page"))
            .navigationBarTitleDisplayMode(.inline)
        }

        private var field: SearchField { SearchField(text: $text, prompt: "Search", isFocused: $isFocused) }
    }

    @MainActor
    private struct Screen {
        let window: UIWindow
        let model: Model
        let scrollView: UIScrollView
        let field: UITextField

        init(_ layout: Layout, isActive: Bool = false, pinsHeader: Bool = false) async throws {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            let model = Model(rows: layout.rows)
            model.isActive = isActive
            model.pinsHeader = pinsHeader
            window.rootViewController = UIHostingController(
                rootView: NavigationStack { Page(model: model, isList: layout.isList) }
            )
            window.makeKeyAndVisible()
            try await waitUntil { window.descendants(ofType: UITextField.self).first.map { $0.bounds.height > 0 } ?? false }
            self.window = window
            self.model = model
            scrollView = try #require(window.descendants(ofType: UIScrollView.self).first)
            field = try #require(window.descendants(ofType: UITextField.self).first)
            try await waitUntil { isActive ? isOpen : isFolded }
        }

        /// How much of the field is below the navigation bar.
        var shown: CGFloat {
            let frame = field.convert(field.bounds, to: window)
            return frame.maxY - scrollView.convert(scrollView.bounds, to: window).minY - scrollView.safeAreaInsets.top
        }
        var isFolded: Bool { shown <= 0 && model.search.field.visibleShare == 0 && !scrollView.isDecelerating }
        var isOpen: Bool { shown >= field.bounds.height && model.search.field.visibleShare == 1 && !scrollView.isDecelerating }

        var isAtTheTop: Bool { abs(scrollView.contentOffset.y + scrollView.safeAreaInsets.top) < 1 }

        /// Moves the page by `distance`, past the 10 points a drag takes to start, and calls `held`
        /// before the finger lifts.
        func drag(_ distance: CGFloat, held: () throws -> Void = {}) async throws {
            let start = CGPoint(x: window.bounds.midX, y: window.bounds.midY)
            let end = CGPoint(x: start.x, y: start.y + distance + (distance < 0 ? -10 : 10))
            let finger = try Finger(in: window)
            try finger.down(at: start)
            try await finger.slide(from: start, to: end, steps: 10)
            try await Task.sleep(for: .milliseconds(150))
            try held()
            try finger.up(at: end)
        }

        func close() { window.isHidden = true }
    }

    @Test("a pull shows the field under the finger, which folds again from less than half", arguments: Layout.allCases)
    func aShortPullFoldsAgain(layout: Layout) async throws {
        let screen = try await Screen(layout)
        defer { screen.close() }

        try await screen.drag(14) {
            #expect((0.1...0.5).contains(screen.model.search.field.visibleShare))
        }
        try await waitUntil { screen.isFolded }

        #expect(screen.isFolded && screen.shown > -screen.field.bounds.height)
    }

    @Test("a pull past half the field leaves it open, and a scroll past half folds it", arguments: Layout.allCases)
    func halfDecides(layout: Layout) async throws {
        let screen = try await Screen(layout)
        defer { screen.close() }

        try await screen.drag(36) {
            #expect((0.5..<1).contains(screen.model.search.field.visibleShare))
        }
        try await waitUntil { screen.isOpen }
        #expect(screen.isOpen)

        try await screen.drag(-12)
        try await waitUntil { screen.isOpen }
        #expect(screen.isOpen, "less than half scrolled away")

        try await screen.drag(-36)
        try await waitUntil { screen.isFolded }
        #expect(screen.isFolded)
    }

    @Test("a pull through the field refreshes once and leaves the field open", arguments: Layout.allCases)
    func aLongPullRefreshes(layout: Layout) async throws {
        let screen = try await Screen(layout)
        defer { screen.close() }
        screen.model.holdsRefresh = true

        try await screen.drag(330) { #expect(screen.model.pull.progress == 1) }
        try await waitUntil { screen.model.pull.isRefreshing && screen.isOpen && screen.isAtTheTop }
        #expect(screen.isOpen && screen.isAtTheTop)

        screen.model.holdsRefresh = false
        try await waitUntil { !screen.model.pull.isRefreshing && screen.isOpen }
        #expect(screen.isOpen && screen.isAtTheTop && screen.model.refreshes == 1)
    }

    @Test("a flick down the page folds the field, and coming back to the top leaves it folded", arguments: [Layout.list, .scrollView])
    func comingBackKeepsItFolded(layout: Layout) async throws {
        let screen = try await Screen(layout)
        defer { screen.close() }
        try await screen.drag(60)
        try await waitUntil { screen.isOpen }

        let middle = CGPoint(x: screen.window.bounds.midX, y: screen.window.bounds.midY)
        let above = CGPoint(x: middle.x, y: middle.y - 200)
        try await fingerDrag(from: middle, to: above, over: .milliseconds(120), in: screen.window)
        try await waitUntil { !screen.scrollView.isDecelerating && screen.shown < -400 }
        #expect(screen.shown < -400, "the flick keeps its speed")

        try await fingerDrag(from: above, to: CGPoint(x: middle.x, y: middle.y + 200), over: .milliseconds(80), in: screen.window)
        try await waitUntil { screen.isFolded && abs(screen.shown) < 20 }
        #expect(screen.isFolded)
    }

    @Test("a page that shrinks at the top keeps the field folded")
    func aShrinkingPageKeepsItFolded() async throws {
        let screen = try await Screen(.list)
        defer { screen.close() }

        screen.model.rows = 2
        try await waitUntil { screen.scrollView.contentSize.height < 400 }
        try await waitUntil { screen.isFolded }

        #expect(screen.isFolded)
    }

    @Test("a search that starts on a folded page brings the field back, and few results keep it there", arguments: Layout.allCases)
    func aSearchOpensAFoldedPage(layout: Layout) async throws {
        let screen = try await Screen(layout)
        defer { screen.close() }

        screen.model.isActive = true
        try await waitUntil { screen.isOpen }

        #expect(screen.isOpen)

        screen.model.rows = 2
        try await waitUntil { screen.scrollView.contentSize.height < screen.window.bounds.height }
        try await waitUntil { screen.isOpen }
        #expect(screen.isOpen)
    }

    @Test("a page that opens with its search active shows the field", arguments: Layout.allCases)
    func anActivePageOpensWithTheField(layout: Layout) async throws {
        let screen = try await Screen(layout, isActive: true)
        defer { screen.close() }

        #expect(screen.isOpen)
    }

    @Test("a section header stays pinned under the bar when the finger lifts just past the field")
    func aPinnedHeaderStays() async throws {
        let screen = try await Screen(.list, pinsHeader: true)
        defer { screen.close() }
        let header = { accessibilityElement(labeled: "header", in: screen.window)?.accessibilityFrame.minY ?? -1 }
        var pinned: CGFloat = 0

        try await withAccessibilityAutomation {
            try await screen.drag(-30) { pinned = header() }
            try await Task.sleep(for: .milliseconds(500))
            #expect(pinned > 0 && pinned - header() < screen.field.bounds.height, "\(header()) after \(pinned)")
        }
    }

    @Test("an active search stays open however far the page is scrolled, and folds once it ends there")
    func anActiveSearchStaysOpen() async throws {
        let screen = try await Screen(.list)
        defer { screen.close() }
        try await screen.drag(60)
        try await waitUntil { screen.isOpen }

        screen.model.isActive = true
        try await screen.drag(-200)
        try await waitUntil { screen.shown < -100 }
        #expect(screen.model.search.isOpen)

        screen.model.isActive = false
        try await waitUntil { !screen.model.search.isOpen }
        #expect(!screen.model.search.isOpen)
    }
}
#endif
