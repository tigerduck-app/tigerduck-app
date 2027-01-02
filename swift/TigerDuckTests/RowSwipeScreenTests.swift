#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct RowSwipeScreenTests {
    private final class Runs { var count = 0 }

    nonisolated enum Reach: CaseIterable { case half, edge }

    private struct Page: View {
        let isHardToUndo: Bool
        let runs: Runs

        var body: some View {
            List {
                ForEach(0..<4) { index in
                    Text(verbatim: "Row \(index)")
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .swipeActions { RowSwipeButton.delete("Delete", isHardToUndo: isHardToUndo) { runs.count += 1 } }
                }
            }
            .listStyle(.plain)
        }
    }

    @Test("a swipe half way across runs only what is easy to undo, and one to the edge runs both", arguments: [false, true], Reach.allCases)
    func fullSwipe(isHardToUndo: Bool, reach: Reach) async throws {
        let runs = Runs()
        let window = try ClubScreensTests.show(Page(isHardToUndo: isHardToUndo, runs: runs), look: ClubScreensTests.looks[0])
        defer { window.isHidden = true }
        let list = try await Self.list(in: window)
        try await Self.swipe(row: 1, of: list, reach: reach, in: window)

        let runsNow = reach == .edge || !isHardToUndo
        if runsNow { try await waitUntil { runs.count > 0 } } else { try await Task.sleep(for: .milliseconds(600)) }
        #expect(runs.count == (runsNow ? 1 : 0))
    }

    static func list(in window: UIWindow) async throws -> UICollectionView {
        try await waitUntil { window.descendants(ofType: UICollectionView.self).first?.visibleCells.isEmpty == false }
        return try #require(window.descendants(ofType: UICollectionView.self).first)
    }

    static func swipe(row: Int, of list: UICollectionView, reach: Reach, in window: UIWindow) async throws {
        let cell = try #require(list.cellForItem(at: IndexPath(item: row, section: 0)))
        let start = cell.convert(CGPoint(x: cell.bounds.maxX - 24, y: cell.bounds.midY), to: window)
        let end = CGPoint(x: reach == .edge ? 6 : window.bounds.width * 0.3, y: start.y)
        let finger = try Finger(in: window)
        try finger.down(at: start)
        try await finger.slide(from: start, to: end, steps: 16)
        // Held still before the lift, so the distance decides and not the speed.
        try await Task.sleep(for: .milliseconds(300))
        try finger.up(at: end)
    }
}
#endif
