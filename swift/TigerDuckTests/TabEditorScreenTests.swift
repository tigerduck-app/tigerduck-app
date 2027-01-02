#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct TabEditorScreenTests {
    @Observable
    final class Model {
        var tabs: [AppFeature]
        let drag = ReorderDrag(.grid)
        let adding = ReorderDrag(.column)

        init(_ tabs: [AppFeature]) { self.tabs = tabs }
    }

    private struct Host: View {
        @Bindable var model: Model

        var body: some View {
            TabEditorPage(tabs: $model.tabs, drag: model.drag, adding: model.adding).environment(AppPreferences())
        }
    }

    private static let four = Array(AppFeature.defaultTabs.prefix(AppFeature.maxTabs))
    private static let added = TabEditorView.addableFeatures(besides: four)[0]

    private func onScreen(
        _ tabs: [AppFeature], look: ClubScreensTests.Look = ClubScreensTests.looks[0], height: CGFloat = 812, _ check: (Model, UIWindow) async throws -> Void
    ) async throws {
        try await withAccessibilityAutomation {
            let model = Model(tabs)
            let window = try ClubScreensTests.show(Host(model: model), look: look, height: height)
            defer { window.isHidden = true }
            try await waitUntil { model.drag.frames.count == tabs.count && model.adding.frames[Self.added.rawValue] != nil }
            try await check(model, window)
        }
    }

    private static func centre(_ feature: AppFeature, in drag: ReorderDrag) throws -> CGPoint {
        let frame = try #require(drag.frames[feature.rawValue])
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    private static func drag(
        _ feature: AppFeature, to end: CGPoint, of model: Model, in window: UIWindow, holding: () async throws -> Void = {}
    ) async throws {
        try await drag(from: centre(feature, in: model.adding), to: end, in: window, holding: holding)
    }

    private static func drag(
        from start: CGPoint, to end: CGPoint, in window: UIWindow, holding: () async throws -> Void = {}
    ) async throws {
        let finger = try Finger(in: window)
        try finger.down(at: start)
        try await Task.sleep(for: .milliseconds(450))
        try await finger.slide(from: start, to: end, steps: 16)
        try await Task.sleep(for: .milliseconds(300))
        try await holding()
        try finger.up(at: end)
    }

    @Test("a full bar still lists what could be added, each dimmed and not tappable", arguments: ClubScreensTests.looks)
    func fullBar(look: ClubScreensTests.Look) async throws {
        try await onScreen(Self.four, look: look) { model, window in
            try await waitUntil { accessibilityElement(labeled: Self.added.displayName, in: window) != nil }
            try await Task.sleep(for: .milliseconds(600))
            window.saveSnapshot(as: "tab-editor-full-\(look.testDescription)")
            let heights = model.adding.frames.values.map { $0.height.rounded() }
            #expect(heights.count == TabEditorView.addableFeatures(besides: Self.four).count && Set(heights).count == 1, "\(heights)")
            let card = try #require(accessibilityElement(labeled: Self.added.displayName, in: window))
            #expect(card.accessibilityTraits.contains(.notEnabled))
            try await fingerTap(at: try Self.centre(Self.added, in: model.adding), in: window)
            try await Self.drag(Self.added, to: try Self.centre(Self.four[1], in: model.drag), of: model, in: window)
            #expect(model.tabs == Self.four && model.adding.lift == nil)
        }
    }

    @Test("a card dragged into the bar lands in the gap under the finger", arguments: 0...3)
    func draggedIn(index: Int) async throws {
        let three = Array(Self.four.prefix(3))
        try await onScreen(three) { model, window in
            let frames = try three.map { try #require(model.drag.frames[$0.rawValue]) }
            let x = index < 3 ? frames[index].minX + 6 : frames[2].maxX + 50
            try await Self.drag(Self.added, to: CGPoint(x: x, y: frames[0].midY), of: model, in: window) {
                window.saveSnapshot(as: "tab-editor-over-\(index)")
                #expect(model.tabs == three)
            }
            try await waitUntil { model.tabs.count == 4 }
            var expected = three
            expected.insert(Self.added, at: index)
            #expect(model.tabs == expected)
        }
    }

    @Test("a tab dragged below the bar leaves it, as its remove button would", arguments: 0...3)
    func draggedOut(index: Int) async throws {
        try await onScreen(Self.four) { model, window in
            let tab = Self.four[index]
            let start = try Self.centre(tab, in: model.drag)
            try await Self.drag(from: start, to: CGPoint(x: 200, y: 520), in: window) {
                window.saveSnapshot(as: "tab-editor-out-\(index)")
                #expect(model.tabs == Self.four && model.drag.isLeaving)
            }
            try await waitUntil { model.drag.lift == nil }
            #expect(model.tabs == Self.four.filter { $0 != tab })
            try await waitUntil { accessibilityElement(labeled: tab.displayName, in: window) != nil }
            window.saveSnapshot(as: "tab-editor-left-\(index)")
        }
    }

    @Test("a tab follows the finger off its row, and one brought back or let go above the bar stays")
    func draggedAround() async throws {
        try await onScreen(Self.four) { model, window in
            let start = try Self.centre(Self.four[0], in: model.drag)
            let second = try Self.centre(Self.four[1], in: model.drag)
            try await Self.drag(from: start, to: CGPoint(x: second.x, y: start.y - 60), in: window) {
                let offset = try #require(model.drag.lift?.offset)
                #expect(abs(offset.width - (second.x - start.x)) < 1 && abs(offset.height + 60) < 1, "\(offset)")
                #expect(!model.drag.isLeaving)
            }
            let swapped = [Self.four[1], Self.four[0]] + Self.four.dropFirst(2)
            try await waitUntil { model.tabs == swapped }

            try await waitUntil { model.drag.lift == nil }
            let finger = try Finger(in: window)
            try finger.down(at: start)
            try await Task.sleep(for: .milliseconds(450))
            let below = CGPoint(x: start.x, y: 520)
            try await finger.slide(from: start, to: below, steps: 16)
            try await waitUntil { model.drag.isLeaving }
            try await finger.slide(from: below, to: start, steps: 16)
            try await waitUntil { !model.drag.isLeaving }
            try finger.up(at: start)
            try await waitUntil { model.drag.lift == nil }
            #expect(model.tabs == swapped)
        }
    }

    @Test("a tab out of the bar stays when the finger lifts back inside without another move")
    func liftedInside() async throws {
        try await onScreen(Self.four) { model, window in
            let start = try Self.centre(Self.four[0], in: model.drag)
            let finger = try Finger(in: window)
            try finger.down(at: start)
            try await Task.sleep(for: .milliseconds(450))
            try await finger.slide(from: start, to: CGPoint(x: start.x, y: 520), steps: 16)
            try await waitUntil { model.drag.isLeaving }
            try finger.up(at: start)
            try await waitUntil { model.drag.lift == nil }
            #expect(model.tabs == Self.four)
        }
    }

    @Test("a tab held at the edge of a bar wider than the page scrolls the bar")
    func edgeScroll() async throws {
        try await onScreen(Self.four) { model, window in
            let bar = try #require(window.descendants(ofType: UIScrollView.self).first { $0.contentSize.width > $0.bounds.width + 1 })
            let end = bar.contentSize.width - bar.bounds.width
            let unscrolled = try Self.centre(Self.four[3], in: model.drag).x
            bar.contentOffset.x = end
            try await waitUntil { (model.drag.frames[Self.four[3].rawValue]?.midX ?? unscrolled) < unscrolled - 1 }
            let start = try Self.centre(Self.four[3], in: model.drag)
            try await Self.drag(from: start, to: CGPoint(x: bar.convert(bar.bounds, to: window).minX + 4, y: start.y), in: window) {
                try await waitUntil(timeout: .seconds(10)) { bar.contentOffset.x <= 0 }
            }
            try await waitUntil { model.tabs == [Self.four[3]] + Self.four.dropLast() }
        }
    }

    @Test("a card let go anywhere else goes back, and a tap adds it at the end")
    func goesBack() async throws {
        let three = Array(Self.four.prefix(3))
        try await onScreen(three) { model, window in
            let start = try Self.centre(Self.added, in: model.adding)
            try await Self.drag(Self.added, to: CGPoint(x: start.x + 120, y: start.y + 160), of: model, in: window) {
                window.saveSnapshot(as: "tab-editor-away")
            }
            try await waitUntil { model.adding.lift == nil }
            #expect(model.tabs == three)

            try await fingerTap(at: start, in: window)
            try await waitUntil { model.tabs == three + [Self.added] }
        }
    }

    @Test("the last card reaches the bar although its own place scrolls far off the screen")
    func draggedFromTheEnd() async throws {
        let three = Array(Self.four.prefix(3))
        try await onScreen(three, look: ClubScreensTests.looks[2], height: 420) { model, window in
            let last = try #require(TabEditorView.addableFeatures(besides: three).last)
            let page = try #require(window.descendants(ofType: UIScrollView.self).max { $0.contentSize.height < $1.contentSize.height })
            try await waitUntil { page.contentSize.height > 2 * page.bounds.height }
            page.contentOffset.y = page.contentSize.height - page.bounds.height
            try await waitUntil(timeout: .seconds(10)) { (model.adding.frames[last.rawValue]?.maxY ?? .infinity) < window.bounds.maxY }
            let start = try Self.centre(last, in: model.adding)
            let edge = CGPoint(x: start.x, y: page.adjustedContentInset.top + 4)
            let finger = try Finger(in: window)
            try finger.down(at: start)
            try await Task.sleep(for: .milliseconds(450))
            try await finger.slide(from: start, to: edge, steps: 16)
            try await waitUntil(timeout: .seconds(10)) { (model.drag.frames[three[1].rawValue]?.minY ?? 0) > page.adjustedContentInset.top }
            let bar = try Self.centre(three[1], in: model.drag)
            try await finger.slide(from: edge, to: bar, steps: 8)
            try await Task.sleep(for: .milliseconds(300))
            try finger.up(at: bar)
            try await waitUntil(timeout: .seconds(10)) { model.tabs.count == 4 }
            #expect(model.tabs.contains(last))
        }
    }
}
#endif
