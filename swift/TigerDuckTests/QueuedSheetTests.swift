#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct QueuedSheetTests {
    struct Item: Identifiable { let id: String }

    @Observable
    final class Model {
        var item: Item?
        var itemOfAnotherSheet: Item?
        var dismissals = 0
    }

    private struct Detail: View {
        let name: String
        @State var detent: PresentationDetent

        var body: some View {
            NavigationStack {
                ScrollView { Text(name).frame(maxWidth: .infinity, minHeight: 1200) }
                    .flickClosesSheet(at: detent)
            }
            .flickableDetents(selection: $detent)
        }
    }

    private struct Host: View {
        @Bindable var model: Model
        /// As `EmptyClassroomView` makes its binding: the value of the update it was made in.
        let readsOnce: Bool

        private var item: Binding<Item?> {
            guard readsOnce else { return $model.item }
            let item = model.item
            return Binding(get: { item }, set: { model.item = $0 })
        }

        var body: some View {
            Color.clear.queuedSheet(item: item, onDismiss: { model.dismissals += 1 }) {
                Detail(name: $0.id, detent: $0.id == "large" ? .large : .medium)
            }
            .queuedSheet(item: $model.itemOfAnotherSheet) {
                Detail(name: $0.id, detent: $0.id == "large" ? .large : .medium)
            }
        }
    }

    private static func show(_ model: Model, readsOnce: Bool = false) throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        window.rootViewController = UIHostingController(rootView: Host(model: model, readsOnce: readsOnce))
        window.makeKeyAndVisible()
        return window
    }

    private static func settled(_ root: UIViewController, otherThan previous: UIViewController? = nil) async throws -> UIViewController {
        try await waitUntil {
            guard let shown = root.presentedViewController, shown !== previous else { return false }
            return !shown.isBeingPresented && !shown.isBeingDismissed
        }
        try await Task.sleep(for: .milliseconds(300))
        return try #require(root.presentedViewController)
    }

    private static func tapAbove(_ shown: UIViewController, in window: UIWindow) async throws {
        try await fingerTap(at: CGPoint(x: 201, y: shown.view.frame.minY / 2 + 120), in: window)
    }

    @Test("another item picked while the sheet closes opens at the medium detent once the sheet has closed")
    func anotherItemWhileClosing() async throws {
        let model = Model()
        let window = try Self.show(model)
        defer { window.isHidden = true }
        let root = try #require(window.rootViewController)

        model.item = Item(id: "A")
        let first = try await Self.settled(root)
        let medium = first.view.frame.height
        try await Self.tapAbove(first, in: window)
        try await Task.sleep(for: .milliseconds(150))
        #expect(first.isBeingDismissed)
        model.item = Item(id: "B")

        let second = try await Self.settled(root, otherThan: first)
        #expect(second.view.frame.height == medium)
        #expect(model.item?.id == "B")
        #expect(model.dismissals == 1)
    }

    @Test("a third item picked while the first sheet closes waits for it too")
    func thirdItemWhileClosing() async throws {
        let model = Model()
        let window = try Self.show(model)
        defer { window.isHidden = true }
        let root = try #require(window.rootViewController)

        model.item = Item(id: "A")
        let first = try await Self.settled(root)
        let medium = first.view.frame.height
        model.item = Item(id: "B")
        try await waitUntil { first.isBeingDismissed }
        model.item = Item(id: "C")
        #expect(root.presentedViewController === first)

        let next = try await Self.settled(root, otherThan: first)
        #expect(next.view.frame.height == medium)
        #expect(model.item?.id == "C")
        #expect(model.dismissals == 1)
    }

    @Test("an item picked while a sheet pulled away by a finger still closes opens at the medium detent and stays",
          arguments: ["medium", "large"], ["other", "same", "another sheet"])
    func pickedAfterAPull(from detent: String, next: String) async throws {
        let model = Model()
        let window = try Self.show(model, readsOnce: detent == "medium")
        defer { window.isHidden = true }
        let root = try #require(window.rootViewController)

        model.item = Item(id: detent)
        let first = try await Self.settled(root)
        let start = CGPoint(x: 201, y: detent == "large" ? 300 : 520)
        try await fingerDrag(from: start, to: CGPoint(x: 201, y: start.y + 300), over: .milliseconds(150), in: window)
        try await waitUntil { model.item == nil }
        #expect(first.isBeingDismissed)
        let picked = next == "same" ? detent : "other"
        let sheet = next == "another sheet" ? \Model.itemOfAnotherSheet : \Model.item
        model[keyPath: sheet] = Item(id: picked)

        let second = try await Self.settled(root, otherThan: first)
        if picked != "large" { #expect(second.view.frame.height < window.bounds.height * 0.7) }
        try await Task.sleep(for: .seconds(1))
        #expect(root.presentedViewController === second && !second.isBeingDismissed)
        #expect(model[keyPath: sheet]?.id == picked)
        #expect(model.dismissals == 1)
    }

    @Test("an item picked in another sheet, which closes at the pick, opens at the medium detent and stays")
    func pickedInAnotherSheet() async throws {
        let model = Model()
        let window = try Self.show(model)
        defer { window.isHidden = true }
        let root = try #require(window.rootViewController)

        model.itemOfAnotherSheet = Item(id: "large")
        let picker = try await Self.settled(root)
        model.itemOfAnotherSheet = nil
        model.item = Item(id: "other")

        let second = try await Self.settled(root, otherThan: picker)
        #expect(second.view.frame.height < window.bounds.height * 0.7)
        try await Task.sleep(for: .seconds(1))
        #expect(root.presentedViewController === second && !second.isBeingDismissed)
        #expect(model.item?.id == "other" && model.itemOfAnotherSheet == nil)
        #expect(model.dismissals == 0)
    }

    @Test("an item withdrawn before the sheet it waits for has closed leaves no sheet and reports one dismissal")
    func withdrawnWhileWaiting() async throws {
        let model = Model()
        let window = try Self.show(model)
        defer { window.isHidden = true }
        let root = try #require(window.rootViewController)

        model.item = Item(id: "medium")
        _ = try await Self.settled(root)
        try await fingerDrag(from: CGPoint(x: 201, y: 520), to: CGPoint(x: 201, y: 820), over: .milliseconds(150), in: window)
        try await waitUntil { model.item == nil }
        model.item = Item(id: "other")
        try await Task.sleep(for: .milliseconds(50))
        #expect(model.dismissals == 0)
        model.item = nil

        try await waitUntil { model.dismissals == 1 && root.presentedViewController == nil }
        try await Task.sleep(for: .milliseconds(300))
        #expect(root.presentedViewController == nil)
        #expect(model.dismissals == 1)
    }

    @Test("closing the sheet clears the item and leaves the sheet closed", arguments: [false, true])
    func closingClearsTheItem(readsOnce: Bool) async throws {
        let model = Model()
        let window = try Self.show(model, readsOnce: readsOnce)
        defer { window.isHidden = true }
        let root = try #require(window.rootViewController)

        model.item = Item(id: "A")
        try await Self.tapAbove(try await Self.settled(root), in: window)
        try await waitUntil { model.item == nil && root.presentedViewController == nil && model.dismissals == 1 }
        try await Task.sleep(for: .milliseconds(500))
        #expect(model.item == nil && root.presentedViewController == nil && model.dismissals == 1)
    }
}
#endif
