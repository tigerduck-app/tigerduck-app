#if os(iOS)
import SwiftUI
import Testing
import UIKit

@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct LoadingRevealScreenTests {
    @Observable fileprivate final class Load { var done = false }

    private struct Page: View {
        let load: Load

        var body: some View {
            List {
                if load.done {
                    ForEach(0..<8, id: \.self) { _ in
                        Color.black.frame(height: 80)
                            .revealsAfterLoading()
                            .listRowInsets(EdgeInsets())
                            .listRowSeparator(.hidden)
                    }
                } else {
                    LoadingSkeleton(layout: .rows(count: 4), policy: VisualStylePolicy(preset: .default))
                }
            }
            .listStyle(.plain)
            .loadingReveal()
        }
    }

    @Test(
        "rows that replace a skeleton fade in from the top of the screen down",
        .enabled(if: !UIAccessibility.isReduceMotionEnabled, "Reduce Motion shows the rows without a fade")
    )
    func rowsFadeInFromTheTop() async throws {
        let load = Load()
        let window = try ClubScreensTests.show(Page(load: load), look: ClubScreensTests.looks[0])
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(400))
        let (high, low) = (CGPoint(x: 100, y: 130), CGPoint(x: 100, y: 610))

        load.done = true
        var highFirst = false
        var lowFirst = false
        let start = ContinuousClock.now
        while ContinuousClock.now - start < .seconds(1) {
            let picture = Self.presented(window)
            let highShown = (picture.brightness(at: high) ?? 1) < 0.5
            let lowShown = (picture.brightness(at: low) ?? 1) < 0.5
            if highShown, !lowShown { highFirst = true }
            if lowShown, !highShown { lowFirst = true }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(highFirst, "a moment with the higher row shown and the lower one not yet")
        #expect(!lowFirst, "a moment with the lower row shown before the higher one")
        #expect((window.picture().brightness(at: low) ?? 1) < 0.2)
    }

    /// The window as it shows mid-animation; `drawHierarchy` draws the values animations end at.
    private static func presented(_ window: UIWindow) -> UIImage {
        UIGraphicsImageRenderer(bounds: window.bounds).image { context in
            (window.layer.presentation() ?? window.layer).render(in: context.cgContext)
        }
    }
}
#endif
