#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct ReorderDragTests {
    @Observable
    final class Model {
        let drag = ReorderDrag(.row)
        var ids: [String]? = ["a", "b", "c"]
        @ObservationIgnored var moves: [String] = []

        func dragOverNext(_ id: String) -> Bool {
            guard let ids, let frame = drag.frames[id], drag.pickUp(id, among: ids, at: .zero) else { return false }
            drag.move(to: CGPoint(x: frame.width + 20, y: 90))
            return true
        }

        func drop() { drag.drop { self.moves.append("\($0) to \($1)") } }
    }

    private struct Strip: View {
        let model: Model

        var body: some View {
            if let ids = model.ids {
                HStack {
                    ForEach(ids, id: \.self) { id in
                        Color.red.frame(width: 60, height: 40)
                            .reorderItem(id, in: model.drag, plate: ReorderPlate(shape: AnyShape(.rect)))
                    }
                }
                .reorderArea(model.drag, ids: ids)
            }
        }
    }

    private func onScreen(_ check: (Model) async throws -> Void) async throws {
        let model = Model()
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Strip(model: model))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await waitUntil { model.drag.frames.count == 3 }
        try await check(model)
    }

    @Test("a drop is handed over once it has landed, and no other item is picked up before")
    func handsOverOnLanding() async throws {
        try await onScreen { model in
            try #require(model.dragOverNext("a"))
            #expect(model.drag.heldID == "a")
            model.drop()
            #expect(model.drag.heldID == nil && model.drag.liftedID == "a" && model.moves.isEmpty)
            #expect(!model.dragOverNext("b"))
            try await waitUntil { model.drag.lift == nil }
            #expect(model.moves == ["a to b"])
            #expect(model.dragOverNext("b"))
        }
    }

    @Test("a page left while a drop lands still gets it, once")
    func handsOverWhenThePageGoes() async throws {
        try await onScreen { model in
            try #require(model.dragOverNext("a"))
            model.drop()
            model.ids = nil
            try await waitUntil { model.drag.lift == nil }
            model.drag.finish()
            #expect(model.moves == ["a to b"])
        }
    }

    @Test("items that change while a drop lands keep their new order")
    func dropsNothingOnOtherItems() async throws {
        try await onScreen { model in
            try #require(model.dragOverNext("a"))
            model.drop()
            model.ids = ["c", "b", "a"]
            try await waitUntil { model.drag.lift == nil }
            #expect(model.moves.isEmpty)
        }
    }

    @Test("an item put back, or still held when the page goes, moves nothing", arguments: [true, false])
    func movesNothing(putsBack: Bool) async throws {
        try await onScreen { model in
            try #require(model.dragOverNext("a"))
            if putsBack { model.drag.putBack() } else { model.ids = nil }
            try await waitUntil { model.drag.lift == nil }
            #expect(model.moves.isEmpty)
        }
    }

    @Test("a drop cut short does not end the next drag when its landing would have")
    func landingEndsOnlyItself() async throws {
        try await onScreen { model in
            try #require(model.dragOverNext("a"))
            model.drop()
            model.drag.abandon()
            try #require(model.dragOverNext("a"))
            try await Task.sleep(for: .milliseconds(600))
            #expect(model.drag.heldID == "a")
        }
    }
}
#endif
