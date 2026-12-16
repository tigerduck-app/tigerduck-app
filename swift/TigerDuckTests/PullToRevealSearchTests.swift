#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
struct PullToRevealSearchTests {
    @Observable
    final class Flag {
        var isRevealed = false
        var isActive: Bool
        var reportedOffset: CGFloat = 0

        init(isActive: Bool) {
            self.isActive = isActive
        }
    }

    private struct Page: View {
        @Bindable var flag: Flag

        var body: some View {
            List(0..<80, id: \.self) { Text(verbatim: "row \($0)") }
                .pullToRevealSearch(isRevealed: $flag.isRevealed, isActive: flag.isActive)
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, offset in
                    flag.reportedOffset = offset
                }
        }
    }

    private static func show(_ flag: Flag) async throws -> (UIWindow, UIScrollView) {
        let host = UIHostingController(rootView: Page(flag: flag))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.layoutIfNeeded()
        try await waitUntil { host.view.descendants(ofType: UIScrollView.self).first.map { $0.contentSize.height > $0.bounds.height } ?? false }
        return (window, try #require(host.view.descendants(ofType: UIScrollView.self).first))
    }

    @Test(arguments: [false, true])
    func aPullRevealsAndAScrollFoldsUnlessTheSearchIsActive(isActive: Bool) async throws {
        let flag = Flag(isActive: isActive)
        let (window, scrollView) = try await Self.show(flag)
        let top = -scrollView.adjustedContentInset.top
        #expect(!flag.isRevealed, "hidden at rest")

        scrollView.contentOffset.y = top - 60
        try await waitUntil { flag.isRevealed }
        #expect(flag.isRevealed, "a pull past the top reveals it")

        scrollView.contentOffset.y = top + 200
        try await waitUntil { flag.reportedOffset > 100 && flag.isRevealed == isActive }
        #expect(flag.isRevealed == isActive, "a scroll folds it, unless the search is active")

        window.isHidden = true
    }

    @Test("a search that ends while the list is scrolled away folds")
    func anEndedSearchFolds() async throws {
        let flag = Flag(isActive: true)
        let (window, scrollView) = try await Self.show(flag)
        defer { window.isHidden = true }
        let top = -scrollView.adjustedContentInset.top
        scrollView.contentOffset.y = top - 60
        try await waitUntil { flag.isRevealed }
        scrollView.contentOffset.y = top + 200
        try await waitUntil { flag.reportedOffset > 100 }
        #expect(flag.isRevealed)

        flag.isActive = false
        try await waitUntil { !flag.isRevealed }
        #expect(!flag.isRevealed)
    }
}
#endif
