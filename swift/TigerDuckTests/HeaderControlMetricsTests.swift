#if os(iOS)
import SwiftUI
import Testing
import UIKit

@testable import TigerDuck

/// The header ⋯ menu on Home and Class table is sized against the Calendar "Today"
/// button: equal below iOS 26, about 1.3x on 26, where `.buttonStyle(.glass)`
/// is much tighter than a glass backing behind an icon wants to be. Today's
/// height is Apple's and differs per OS version, so only this test keeps the
/// two from drifting when either side changes.
///
/// Heights come from a laid-out window, not `sizeThatFits`: the ideal size a
/// hosting controller reports is not what a button style lays out to.
@MainActor
@Suite("Header control metrics")
struct HeaderControlMetricsTests {

    private final class Box: @unchecked Sendable { var size = CGSize(width: -1, height: -1) }

    private func renderedHeight(_ view: some View) -> CGFloat {
        renderedSize(view).height
    }

    private func renderedSize(_ view: some View) -> CGSize {
        let box = Box()
        let probe = view.background(
            GeometryReader { geometry -> Color in
                box.size = geometry.size
                return Color.clear
            }
        )
        let host = UIHostingController(
            rootView: VStack(spacing: 0) { probe; Spacer() }
                .frame(width: 400, height: 300)
        )
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 300))
        window.rootViewController = host
        window.isHidden = false
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        return box.size
    }

    private var todayButton: some View {
        Button {} label: {
            Text(String(localized: "calendar_today"))
                .font(.caption.weight(.semibold))
        }
        .modifier(GlassTextButtonModifier())
    }

    private var headerCapsule: some View {
        HeaderMenuButton(accessibilityLabel: "") { Button("") {} }
    }

    @Test("the header button keeps its intended relationship to Today")
    func capsuleTracksTodayButton() {
        let today = renderedHeight(todayButton)
        let capsule = renderedHeight(headerCapsule)
        let os = UIDevice.current.systemVersion

        if #available(iOS 26, *) {
            // About 1.3x Today here: `.buttonStyle(.glass)` is sized for one short word, and at
            // its 28.33pt the glass behind an icon reads as a sliver. The band is wide because
            // Today's height is Apple's; it catches a collapse to Today's size or a runaway.
            let ratio = capsule / today
            #expect(
                ratio > 1.15 && ratio < 1.45,
                "capsule \(capsule)pt is \(ratio)x Today \(today)pt on iOS \(os) — expected ~1.3x"
            )
        } else {
            #expect(
                abs(capsule - today) <= 1,
                "capsule \(capsule)pt vs Today \(today)pt on iOS \(os) — they should read as one size"
            )
        }

        #expect(capsule >= today - 1, "capsule \(capsule)pt is shorter than Today \(today)pt")
    }

    @Test("the mail filter is a circle the size of the menu button", arguments: [false, true])
    func unreadFilterMatchesMenuButton(isOn: Bool) {
        let menu = renderedSize(headerCapsule)
        let filter = renderedSize(
            HeaderUnreadFilter(unreadOnly: .constant(isOn), accessibilityLabel: "", markAllReadTitle: "", markAllRead: nil)
        )
        #expect(filter == menu, "filter \(filter) vs menu \(menu)")
        #expect(filter.width == filter.height, "filter \(filter)")
    }

    @Test("the header glyph carries the same optical weight as Today's label")
    func glyphMatchesTodayLabel() {
        let label = renderedHeight(
            Text(String(localized: "calendar_today")).font(.caption.weight(.semibold))
        )
        let glyph = renderedHeight(
            Image(systemName: "plus").font(.subheadline.weight(.medium))
        )
        #expect(abs(glyph - label) <= 1.5, "glyph \(glyph)pt vs Today label \(label)pt")
    }
}
#endif
