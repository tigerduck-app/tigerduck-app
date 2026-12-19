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
        var dismissals = 0
    }

    private struct Detail: View {
        let name: String
        @State private var detent: PresentationDetent = .medium

        var body: some View {
            NavigationStack {
                ScrollView { Text(name).frame(maxWidth: .infinity, minHeight: 1200) }
            }
            .presentationDetents([.medium, .large], selection: $detent)
        }
    }

    private struct Host: View {
        @Bindable var model: Model

        var body: some View {
            Color.clear.queuedSheet(item: $model.item, onDismiss: { model.dismissals += 1 }) { Detail(name: $0.id) }
        }
    }

    private static func show(_ model: Model) throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        window.rootViewController = UIHostingController(rootView: Host(model: model))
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

    @Test("closing the sheet clears the item")
    func closingClearsTheItem() async throws {
        let model = Model()
        let window = try Self.show(model)
        defer { window.isHidden = true }
        let root = try #require(window.rootViewController)

        model.item = Item(id: "A")
        try await Self.tapAbove(try await Self.settled(root), in: window)
        try await waitUntil { model.item == nil && root.presentedViewController == nil }
        #expect(model.dismissals == 1)
    }
}
#endif
