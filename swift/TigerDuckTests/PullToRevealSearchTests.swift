#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct PullToRevealSearchTests {
    enum Layout: CaseIterable {
        case list, shortList, groupedList, scrollView, shortScrollView

        var rows: Int { self == .shortList || self == .shortScrollView ? 3 : 80 }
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
        var showsSheet = false
        var rows: Int

        init(rows: Int) { self.rows = rows }

        func refresh() async {
            refreshes += 1
            while holdsRefresh { try? await Task.sleep(for: .milliseconds(10)) }
        }
    }

    private struct Page: View {
        @Bindable var model: Model
        let layout: Layout
        @State private var text = ""
        @FocusState private var isFocused: Bool

        var body: some View {
            Group {
                switch layout {
                case .list, .shortList:
                    List {
                        field.listRow(revealedBy: model.search)
                        if model.pinsHeader { Section { Text(verbatim: "first") } header: { Text(verbatim: "header") } }
                        ForEach(0..<model.rows, id: \.self) { Text(verbatim: "row \($0)") }
                    }
                    .listStyle(.plain)
                case .groupedList:
                    List {
                        field.groupedListRow(revealedBy: model.search)
                        ForEach(0..<model.rows / 8, id: \.self) { section in
                            Section { ForEach(0..<8) { Text(verbatim: "row \($0)") } } header: { Text(verbatim: "header \(section)") }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .contentMargins(.top, 0, for: .scrollContent)
                case .scrollView, .shortScrollView:
                    ScrollView {
                        field.padding(.top, 12).revealed(by: model.search)
                        ForEach(0..<model.rows, id: \.self) { Text(verbatim: "row \($0)").frame(height: 44) }
                    }
                }
            }
            .pullToRevealSearch(model.search, isActive: model.isActive)
            .pullToRefresh(model.pull) { await model.refresh() }
            .sheet(isPresented: $model.showsSheet) { List(0..<80, id: \.self) { Text(verbatim: "sheet \($0)") } }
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
                rootView: NavigationStack { Page(model: model, layout: layout) }
            )
            window.makeKeyAndVisible()
            try await waitUntil { window.descendants(ofType: UITextField.self).first.map { $0.bounds.height > 0 } ?? false }
            self.window = window
            self.model = model
            field = try #require(window.descendants(ofType: UITextField.self).first)
            scrollView = try #require(field.enclosing(UIScrollView.self))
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

        /// UIKit's own answer to a tap on the time, which no public call starts.
        func tapStatusBar() throws {
            let manager = try #require(window.windowScene?.statusBarManager)
            let action = try #require(NSClassFromString("UIStatusBarTapAction") as? NSObject.Type)
            let make = NSSelectorFromString("initWithType:xPosition:"), handle = NSSelectorFromString("handleTapAction:")
            try #require(action.instancesRespond(to: make) && manager.responds(to: handle))
            typealias Make = @convention(c) (AnyObject, Selector, Int, CGFloat) -> Unmanaged<AnyObject>
            let blank = try #require(action.perform(NSSelectorFromString("alloc"))).takeUnretainedValue()
            let tap = unsafeBitCast(action.instanceMethod(for: make), to: Make.self)(blank, make, 0, window.bounds.midX)
            manager.perform(handle, with: tap.takeUnretainedValue())
        }

        func close() { window.isHidden = true }
    }

    @MainActor
    private final class Frames: NSObject {
        private(set) var values: [CGFloat] = []
        private let value: () -> CGFloat
        private var link: CADisplayLink?

        init(of value: @escaping () -> CGFloat) { self.value = value }

        func start() {
            link = CADisplayLink(target: self, selector: #selector(frame))
            link?.add(to: .main, forMode: .common)
        }

        func stop() { link?.invalidate() }

        var trace: [CGFloat] {
            values.reduce(into: []) { if $0.last != $1 { $0.append($1) } }
        }

        @objc private func frame() { values.append(value()) }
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

    enum Fold: CaseIterable { case heldPull, quickPull }

    @Test("the field slides away frame by frame, whether the finger was held or let go in motion", arguments: Layout.allCases, Fold.allCases)
    func foldingIsAnimated(layout: Layout, fold: Fold) async throws {
        let screen = try await Screen(layout)
        defer { screen.close() }
        let frames = Frames { screen.shown }

        switch fold {
        case .heldPull:
            try await screen.drag(20) { frames.start() }
        case .quickPull:
            frames.start()
            let start = CGPoint(x: screen.window.bounds.midX, y: screen.window.bounds.midY)
            try await fingerDrag(from: start, to: CGPoint(x: start.x, y: start.y + 30), over: .milliseconds(60), in: screen.window)
        }
        try await waitUntil { screen.isFolded }
        try await Task.sleep(for: .milliseconds(300))
        frames.stop()

        let highest = try #require(frames.values.max()), lowest = try #require(frames.values.min())
        let steps = zip(frames.values, frames.values.dropFirst()).map { $0 - $1 }
        #expect(highest - lowest > 10 && frames.values.last == lowest, "\(frames.trace)")
        #expect(try #require(steps.max()) < 5, "\(frames.trace)")
    }

    @Test("a tap on the time scrolls up to the field and leaves it open, without turning back",
          arguments: Layout.allCases, [0, 100, 1500] as [CGFloat])
    func statusBarTapShowsTheField(layout: Layout, from distance: CGFloat) async throws {
        guard layout.rows > 10 || distance == 0 else { return }
        let screen = try await Screen(layout)
        defer { screen.close() }
        for _ in 0..<Int((distance / 300).rounded(.up)) { try await screen.drag(-min(distance, 300)) }
        try await waitUntil { !screen.scrollView.isDecelerating && !screen.scrollView.isDragging }
        let frames = Frames { screen.shown }
        frames.start()

        try screen.tapStatusBar()
        _ = try await PageMenuScreenTests.holds(within: .seconds(3)) { screen.isOpen && screen.isAtTheTop }
        try await Task.sleep(for: .milliseconds(500))
        frames.stop()

        #expect(screen.isOpen && screen.isAtTheTop, "\(frames.trace)")
        #expect(zip(frames.values, frames.values.dropFirst()).allSatisfy { $1 >= $0 - 0.5 }, "\(frames.trace)")
    }

    @Test("a tap on the time scrolls the sheet over the page and leaves the page's field folded")
    func statusBarTapOverASheet() async throws {
        let screen = try await Screen(.list)
        defer { screen.close() }
        screen.model.showsSheet = true
        try await waitUntil { screen.window.descendants(ofType: UICollectionView.self).count == 2 }
        let sheet = try #require(screen.window.descendants(ofType: UICollectionView.self).first { $0 !== screen.scrollView })
        try await Task.sleep(for: .seconds(1))
        let top = sheet.contentOffset.y
        sheet.contentOffset.y = top + 600

        try screen.tapStatusBar()

        try await waitUntil { abs(sheet.contentOffset.y - top) < 1 }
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

    @Test("a flick down the page folds the field, and coming back to the top leaves it folded", arguments: [Layout.list, .groupedList, .scrollView])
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

    @Test("a search cleared with the field partly scrolled away brings the whole field back", arguments: Layout.allCases)
    func aClearedSearchSettlesTheField(layout: Layout) async throws {
        let screen = try await Screen(layout, isActive: true)
        defer { screen.close() }
        screen.model.rows = 0
        try await waitUntil { screen.scrollView.contentSize.height < 100 }
        try await screen.drag(-18)
        try await waitUntil { !screen.scrollView.isDecelerating && !screen.scrollView.isDragging }
        #expect((0.05..<0.95).contains(screen.model.search.field.visibleShare), "\(screen.model.search.field.visibleShare)")

        screen.model.rows = layout.rows
        screen.model.isActive = false

        try await waitUntil { screen.isOpen && screen.isAtTheTop }
        try await Task.sleep(for: .milliseconds(300))
        #expect(screen.isOpen && screen.isAtTheTop, "\(screen.shown) \(screen.scrollView.contentOffset) \(screen.scrollView.contentSize) \(screen.model.search.isOpen) \(screen.model.search.missingLength)")
    }

    @Test("only the page's own scroll view shades the bar")
    @available(iOS 26, *)
    func onePageShadesTheBar() async throws {
        let screen = try await Screen(.scrollView)
        defer { screen.close() }
        let others = screen.window.descendants(ofType: UIScrollView.self).filter { $0 !== screen.scrollView }
        let areHidden = others.map(\.topEdgeEffect.isHidden)

        #expect(areHidden == [true])
    }

    @Test("a drag puts the keyboard away", arguments: Layout.allCases)
    func dragEndsTyping(layout: Layout) async throws {
        let screen = try await Screen(layout)
        defer { screen.close() }
        #expect([.onDrag, .onDragWithAccessory].contains(screen.scrollView.keyboardDismissMode))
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
