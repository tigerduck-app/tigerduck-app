import SwiftUI
import Testing
@testable import TigerDuck

@MainActor
struct PullLimitTests {
    private static let start = ContinuousClock.now

    private static func at(_ seconds: Double) -> ContinuousClock.Instant { start + .seconds(seconds) }

    private static func finish(_ pull: PullRefresh) async { await pull.finish {} }

    @Test("five pulls in thirty seconds refresh, over all pages, and the sixth waits until the first is thirty seconds old")
    func theSixthPullWaits() async {
        let limit = PullLimit()
        let pages = (0..<2).map { _ in PullRefresh(limit: limit) }
        for (index, seconds) in [0.0, 4, 8, 12, 16].enumerated() {
            let page = pages[index % 2]
            #expect(page.start(at: Self.at(seconds)) == .started)
            await Self.finish(page)
        }

        #expect(pages[1].start(at: Self.at(20)) == .heldBack)
        #expect(pages[1].heldBackUntil == Self.at(30))
        #expect(!pages[1].isRefreshing)
        #expect(pages[0].heldBackUntil == nil)
        #expect(pages[0].start(at: Self.at(29.9)) == .heldBack)

        #expect(pages[1].start(at: Self.at(30)) == .started)
        #expect(pages[1].heldBackUntil == nil)
        #expect(pages[0].start(at: Self.at(31)) == .heldBack)
        #expect(pages[0].heldBackUntil == Self.at(34))
    }

    @Test("a pull during the page's own refresh starts nothing and does not count")
    func aPullDuringARefreshDoesNotCount() async {
        let pull = PullRefresh(limit: PullLimit())
        #expect(pull.start(at: Self.at(0)) == .started)
        for _ in 0..<10 { #expect(pull.start(at: Self.at(1)) == .alreadyRefreshing) }
        await Self.finish(pull)
        for seconds in 2..<6 {
            #expect(pull.start(at: Self.at(Double(seconds))) == .started)
            await Self.finish(pull)
        }
        for _ in 0..<3 { #expect(pull.isHeldBack(at: Self.at(6))) }
        #expect(pull.start(at: Self.at(6)) == .heldBack)
        #expect(!pull.isHeldBack(at: Self.at(30)))
    }

    @Test("pulls while the page loads on its own do not count")
    func aPullDuringThePagesOwnLoadDoesNotCount() async {
        let limit = PullLimit(), pull = PullRefresh(limit: limit)
        await pull.loadUncounted {
            for _ in 0..<10 { #expect(pull.start(at: Self.at(0)) == .alreadyRefreshing) }
        }
        #expect(limit.wait(at: Self.at(0)) == nil)
        #expect(pull.start(at: Self.at(0)) == .started)
    }
}

#if os(iOS)
@MainActor
@Suite(.serialized)
struct RetryButtonScreenTests {
    @Test("Try again counts with the pulls: the sixth in thirty seconds only says so")
    func theSixthRetryWaits() async throws {
        try await withAccessibilityAutomation {
            var retries = 0
            let limit = PullLimit()
            let window = try ClubScreensTests.show(
                RetryButton(limit: limit) { retries += 1 }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .toastHost(),
                look: ClubScreensTests.Look(style: .light, textSize: .large)
            )
            defer { window.isHidden = true }
            limit.noteStart(at: .now)
            let label = String(localized: "action_retry")
            try await waitUntil { accessibilityElement(labeled: label, in: window) != nil }
            let button = try #require(accessibilityElement(labeled: label, in: window))
            for _ in 0..<4 { _ = button.accessibilityActivate() }
            #expect(retries == 4)
            #expect(!ClubScreensTests.shows(String(localized: PullLimit.reachedMessage), in: window))
            _ = button.accessibilityActivate()
            try await waitUntil { ClubScreensTests.shows(String(localized: PullLimit.reachedMessage), in: window) }
            #expect(retries == 4)
        }
    }
}
#endif
