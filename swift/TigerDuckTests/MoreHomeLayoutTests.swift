#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct MoreHomeLayoutTests {
    enum Look: String, CaseIterable {
        case light, dark, largestText
    }

    /// The bar caps its text size, so the heading is never narrower than at the default size.
    private static var headingWidthAtDefaultSize: CGFloat {
        UIHostingController(rootView: Text(String(localized: "feature_more"))
            .font(TigerDuckTheme.Typography.title)
            .environment(\.dynamicTypeSize, .large))
            .sizeThatFits(in: CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)).width
    }

    @Test("More's heading and gear sit in the bar once each, whole and apart",
          arguments: [375, 402] as [CGFloat], Look.allCases)
    func headingAndGearFit(width: CGFloat, look: Look) async throws {
        try await withAccessibilityAutomation {
            let window = try MoreScreen.window(
                width: width, height: width == 375 ? 812 : 874, style: look == .dark ? .dark : .light,
                textSize: look == .largestText ? .accessibilityExtraExtraExtraLarge : nil,
                settings: EmptyView(), feature: EmptyView()
            )
            window.makeKeyAndVisible()
            defer { window.isHidden = true }
            try await waitUntil { MoreScreen.gear(in: window) != nil && !MoreScreen.headings(in: window).isEmpty }
            window.saveSnapshot(as: "more-\(Int(width))-\(look.rawValue)")

            let headings = MoreScreen.headings(in: window).map(\.accessibilityFrame)
            let heading = try #require(headings.first)
            let gearButton = try #require(MoreScreen.gear(in: window))
            let gear = gearButton.accessibilityFrame
            let bar = try #require(window.descendants(ofType: UINavigationBar.self).first { !$0.isHidden })
            let barFrame = bar.convert(bar.bounds, to: window).insetBy(dx: -0.5, dy: -0.5)
            #expect(headings.count == 1, "\(headings)")
            #expect(MoreScreen.headings(in: window).first?.accessibilityTraits.contains(.header) == true)
            #expect(barFrame.contains(heading), "\(heading) outside \(barFrame)")
            #expect(barFrame.contains(gear), "\(gear) outside \(barFrame)")
            #expect(heading.width >= Self.headingWidthAtDefaultSize - 0.5, "\(heading) cut short")
            #expect(heading.maxX < gear.minX, "\(heading) runs into \(gear)")
            // iOS 26 reports the 44 pt gear as 43.99999999999999 pt tall.
            #expect(gear.width.rounded() >= 44 && gear.height.rounded() >= 44, "\(gear)")
            #expect(gearButton.accessibilityLabel == String(localized: "feature_settings"))
        }
    }

    /// The longest translation of a page that takes `pageHeading`, beside the evaluation page's
    /// two trailing items, or mail's three.
    private struct LongHeadingPage: View {
        static let title = "Évaluation des enseignements"
        let showsUnreadFilter: Bool

        var body: some View {
            List { Text("Row") }
                .pageHeading(Self.title)
                .toolbar {
                    HeaderToolbarItem { SyncStatusDot(servers: [.backend], lastSynced: .hidden) }
                    if showsUnreadFilter {
                        HeaderToolbarItem {
                            HeaderUnreadFilter(
                                unreadOnly: .constant(false), accessibilityLabel: "Unread only",
                                markAllReadTitle: "Mark all read", markAllRead: nil
                            )
                        }
                    }
                    HeaderToolbarItem { OpenInBrowserMenu(url: CourseEvaluations.entryURL) }
                }
        }
    }

    @Test("a long page heading stays clear of the bar's trailing items", arguments: Look.allCases, [false, true])
    func longHeadingFits(look: Look, showsUnreadFilter: Bool) async throws {
        try await withAccessibilityAutomation {
            let path = MoreScreen.Path()
            path.value.append(AppFeature.courseEvaluation)
            let window = try MoreScreen.window(
                path: path, width: 375, height: 812, style: look == .dark ? .dark : .light,
                textSize: look == .largestText ? .accessibilityExtraExtraExtraLarge : nil,
                settings: EmptyView(), feature: LongHeadingPage(showsUnreadFilter: showsUnreadFilter)
            )
            window.makeKeyAndVisible()
            defer { window.isHidden = true }
            let top = { MoreScreen.top(in: window) }
            try? await waitUntil { top().contains { $0.accessibilityLabel == LongHeadingPage.title } }
            try await Task.sleep(for: .milliseconds(500))
            window.saveSnapshot(as: "long-heading-\(look.rawValue)\(showsUnreadFilter ? "-mail" : "")")

            let heading = try #require(
                top().first { $0.accessibilityLabel == LongHeadingPage.title },
                "\(top().map { ($0.accessibilityLabel ?? "-", $0.accessibilityFrame) })"
            ).accessibilityFrame
            let trailing = top().filter { $0.accessibilityFrame.minX > heading.minX && $0.accessibilityLabel != LongHeadingPage.title }
            #expect(trailing.count >= (showsUnreadFilter ? 2 : 1), "\(trailing.map(\.accessibilityLabel))")
            for item in trailing {
                #expect(heading.maxX <= item.accessibilityFrame.minX, "\(heading) runs into \(item.accessibilityFrame)")
            }
            #expect(heading.minX >= 0 && heading.maxX <= 375, "\(heading)")
        }
    }
}
#endif
