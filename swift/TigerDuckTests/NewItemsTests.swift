#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
struct NewItemsTests {
    private typealias Shown = NewItems<Int>.Shown
    private static let all: (Int, Set<Int>) -> Bool = { _, _ in true }

    @Test("an item that joins a list is new for a moment, before and after the update that brought it ends")
    func joins() {
        var now = ContinuousClock.now
        let items = NewItems<Int> { now }
        #expect(items.arrivals(in: Shown(ids: [1, 2]), where: Self.all).ids.isEmpty)
        items.note(Shown(ids: [1, 2]), where: Self.all)
        let joined = Shown(ids: [3, 1, 2])
        #expect(items.arrivals(in: joined, where: Self.all).ids == [3])

        items.note(joined, where: Self.all)
        let arrivals = items.arrivals(in: joined, where: Self.all)
        #expect(arrivals.holds(3, now: now))
        #expect(!arrivals.holds(1, now: now))
        now += .seconds(1)
        #expect(!arrivals.holds(3, now: now))
        #expect(items.arrivals(in: Shown(ids: [1, 2]), where: Self.all) == Arrivals())
    }

    @Test("an item that joins a list whose last one left is new, unlike a first load's and one that comes back")
    func joinsAnEmptiedList() {
        let items = NewItems<Int>()
        items.note(Shown(ids: [], list: "incomplete"), where: Self.all)
        #expect(items.arrivals(in: Shown(ids: [1], list: "incomplete"), where: Self.all).ids.isEmpty)
        items.note(Shown(ids: [1], list: "incomplete"), where: Self.all)
        items.note(Shown(ids: [], list: "incomplete"), where: Self.all)
        #expect(items.arrivals(in: Shown(ids: [1, 2], list: "incomplete"), where: Self.all).ids == [2])
        #expect(items.arrivals(in: Shown(ids: [2], list: "all"), where: Self.all).ids.isEmpty)

        items.note(Shown(ids: [], list: "all"), where: Self.all)
        #expect(items.arrivals(in: Shown(ids: [2], list: "all"), where: Self.all).ids.isEmpty)
    }

    @Test("a filter's other items, another folder's and those only read later are not new")
    func otherLists() {
        let items = NewItems<Int>()
        items.note(Shown(ids: [1, 2], list: "incomplete"), where: Self.all)
        #expect(items.arrivals(in: Shown(ids: [1, 2, 3], list: "all"), where: Self.all).ids.isEmpty)
        #expect(items.arrivals(in: Shown(ids: [4, 5], list: "incomplete"), where: Self.all).ids.isEmpty)
        #expect(items.arrivals(in: Shown(ids: [1, 2, 3], list: "incomplete")) { _, _ in false }.ids.isEmpty)
    }

    @Test("a mail is new above the newest of its folder, not on an older page or in a folder read for the first time")
    func mails() {
        let known: Set<MailListRow.ID> = [.init(folder: "INBOX", uid: 40), .init(folder: "INBOX", uid: 42), .init(folder: "Sent", uid: 90)]
        #expect(MailListRow.ID(folder: "INBOX", uid: 43).arrived(after: known))
        #expect(!MailListRow.ID(folder: "INBOX", uid: 39).arrived(after: known))
        #expect(!MailListRow.ID(folder: "Archive", uid: 7).arrived(after: known))
    }
}

@MainActor
@Suite(.serialized)
struct NewItemsScreenTests {
    @Observable fileprivate final class Items { var ids = [1, 2] }

    private struct Page: View {
        let items: Items

        var body: some View {
            List {
                ForEach(items.ids, id: \.self) { id in
                    Color.black.frame(height: 80)
                        .revealsWhenNew(id)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .revealsNewItems(items.ids)
        }
    }

    @Test(
        "a new row fades in over the rows that were there, which stay in sight",
        .enabled(if: !UIAccessibility.isReduceMotionEnabled, "Reduce Motion shows the row without a fade")
    )
    func newRowFadesIn() async throws {
        let items = Items()
        let window = try ClubScreensTests.show(Page(items: items), look: ClubScreensTests.looks[0])
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(400))
        let (top, below) = (CGPoint(x: 100, y: 100), CGPoint(x: 100, y: 180))
        #expect((window.picture().brightness(at: top) ?? 1) < 0.2)

        items.ids.insert(0, at: 0)
        var levels: [CGFloat] = []
        var belowStays = true
        let start = ContinuousClock.now
        while ContinuousClock.now - start < .seconds(1) {
            let picture = LoadingRevealScreenTests.presented(window)
            levels.append(picture.brightness(at: top) ?? 1)
            if (picture.brightness(at: below) ?? 1) > 0.5 { belowStays = false }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(levels.contains { $0 > 0.6 }, "\(levels)")
        #expect(levels.contains { (0.2...0.6).contains($0) }, "\(levels)")
        #expect((levels.last ?? 1) < 0.1)
        #expect(belowStays)
    }
}
#endif
