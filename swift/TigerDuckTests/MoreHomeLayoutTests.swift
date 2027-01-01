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

    @Test("a long page heading stays clear of the bar's trailing items",
          arguments: [(.light, 320, false)] + Look.allCases.flatMap { [($0, 375, false), ($0, 375, true)] } as [(Look, CGFloat, Bool)])
    func longHeadingFits(look: Look, width: CGFloat, showsUnreadFilter: Bool) async throws {
        try await withAccessibilityAutomation {
            let path = MoreScreen.Path()
            path.value.append(AppFeature.courseEvaluation)
            let window = try MoreScreen.window(
                path: path, width: width, height: 812, style: look == .dark ? .dark : .light,
                textSize: look == .largestText ? .accessibilityExtraExtraExtraLarge : nil,
                settings: EmptyView(), feature: LongHeadingPage(showsUnreadFilter: showsUnreadFilter)
            )
            window.makeKeyAndVisible()
            defer { window.isHidden = true }
            let top = { MoreScreen.top(in: window) }
            try? await waitUntil { top().contains { $0.accessibilityLabel == LongHeadingPage.title } }
            try await Task.sleep(for: .milliseconds(500))
            window.saveSnapshot(as: "long-heading-\(Int(width))-\(look.rawValue)\(showsUnreadFilter ? "-mail" : "")")

            let heading = try #require(
                top().first { $0.accessibilityLabel == LongHeadingPage.title },
                "\(top().map { ($0.accessibilityLabel ?? "-", $0.accessibilityFrame) })"
            ).accessibilityFrame
            let trailing = top().filter { $0.accessibilityFrame.minX > heading.minX && $0.accessibilityLabel != LongHeadingPage.title }
            #expect(trailing.count >= (showsUnreadFilter ? 2 : 1), "\(trailing.map(\.accessibilityLabel))")
            for item in trailing {
                #expect(heading.maxX <= item.accessibilityFrame.minX, "\(heading) runs into \(item.accessibilityFrame)")
            }
            #expect(heading.minX >= 0 && heading.maxX <= width, "\(heading)")
        }
    }

    @Test("a pull shows the pen pal requests page's status dot clear of its title on a small phone", arguments: [320, 375] as [CGFloat])
    func requestsHeaderFits(width: CGFloat) async throws {
        try await withAccessibilityAutomation {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: width, height: 812)
            window.rootViewController = UIHostingController(rootView: NavigationStack(path: .constant([0])) {
                Text(verbatim: "root").navigationDestination(for: Int.self) { _ in PenPalRequestsView(signIn: DemoAccountTests.demoSignIn()) }
            })
            window.makeKeyAndVisible()
            defer { window.isHidden = true }
            let title = String(localized: "pen_pal_requests_title")
            let header = { MoreScreen.top(in: window) }
            try await waitUntil { header().contains { $0.accessibilityLabel == title } }
            try await Task.sleep(for: .milliseconds(500))
            let before = Set(header().compactMap(\.accessibilityLabel))

            let finger = try Finger(in: window)
            let (start, end) = (CGPoint(x: width / 2, y: 300), CGPoint(x: width / 2, y: 380))
            try finger.down(at: start)
            try await finger.slide(from: start, to: end, steps: 10)
            defer { try? finger.up(at: end) }
            try await waitUntil { header().contains { !before.contains($0.accessibilityLabel ?? "") } }

            window.saveSnapshot(as: "pen-pal-requests-header-\(Int(width))")
            let heading = try #require(header().first { $0.accessibilityLabel == title }).accessibilityFrame
            let dot = try #require(header().first { !before.contains($0.accessibilityLabel ?? "") }).accessibilityFrame
            #expect(heading.maxX <= dot.minX && dot.maxX <= width)
        }
    }

    @Test("the pen pals page's bar holds its title, the turning dot and every button, the requests on ⋯ where a phone is narrow",
          arguments: [320, 375, 390, 402] as [CGFloat])
    func penPalsHeaderFits(width: CGFloat) async throws {
        try await withAccessibilityAutomation {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: width, height: 812)
            let pull = PullRefresh(limit: PullLimit()), title = String(localized: "feature_pen_pals")
            #expect(pull.start() == .started)
            let fits = PenPalsToolbar.fitsRequestsButton(on: width)
            window.rootViewController = UIHostingController(rootView: NavigationStack(path: .constant([0])) {
                Text(verbatim: "root").navigationDestination(for: Int.self) { _ in
                    List { Text(verbatim: "Row") }.pageHeading(
                        title, phoneWidth: PenPalsToolbar.headingWidth(on: width, waiting: 2)
                    ) { Text(title) }.toolbar {
                        PenPalsToolbar(
                            pull: pull, waiting: 2, width: width, open: { _ in }, showCode: {},
                            askForStudentId: {}, resetLink: {},
                            link: { PenPalLinkModel(signIn: DemoAccountTests.demoSignIn(), studentId: nil) }
                        )
                    }
                }
            })
            window.makeKeyAndVisible()
            defer { window.isHidden = true }
            let header = { MoreScreen.top(in: window) }
            try await waitUntil { header().contains { $0.accessibilityLabel == title } }
            try await Task.sleep(for: .milliseconds(500))
            window.saveSnapshot(as: "pen-pals-header-\(Int(width))")

            let heading = try #require(header().first { $0.accessibilityLabel == title }).accessibilityFrame
            let requests = fits ? [String(localized: "pen_pal_requests_title")] : []
            let radius = HeaderMenuButton<EmptyView>.height / 2
            var edge = heading.maxX
            for label in [String(localized: "sync_status_syncing")] + requests
                + [String(localized: "pen_pal_add_title"), String(localized: "action_more_actions")] {
                let frame = try #require(header().first { $0.accessibilityLabel == label }, "\(label)").accessibilityFrame
                let drawn = (frame.midX - radius, frame.midX + radius)
                #expect(edge <= drawn.0 && drawn.1 <= width, "\(label) \(edge) \(drawn)")
                edge = drawn.1
            }
            #expect(header().contains { $0.accessibilityLabel == String(localized: "pen_pal_requests_title") } == fits)
        }
    }

    @Test("the longest greeting the portal takes gets two lines clear of Home's own trailing items",
          arguments: [
              (.light, 375, false), (.dark, 375, false), (.largestText, 375, false), (.light, 320, false),
              (.light, 440, false), (.light, 375, true), (.light, 402, true),
          ] as [(Look, CGFloat, Bool)],
          ["期末考週加油，寒假快到了，記得多喝水早點休息喔！", "Good luck on finals week, winter break is close!"])
    func longGreetingFits(screen: (look: Look, width: CGFloat, isEmbedded: Bool), greeting: String) async throws {
        let (look, width, isEmbedded) = screen
        try await withAccessibilityAutomation {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: width, height: 812)
            window.overrideUserInterfaceStyle = look == .dark ? .dark : .light
            if look == .largestText { window.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge }
            let home = List { Text("Row") }
                .pageHeading("Home", phoneWidth: HomeView.greetingWidth(on: width, besideBackButton: isEmbedded)) { Text(greeting) }
                .toolbar {
                    HeaderToolbarItem {
                        SyncStatusDot(status: .ok, label: "Moodle", icon: "circle", text: "ok", isLoading: true, lastSynced: .hidden)
                    }
                    HeaderToolbarItem { InboxButton(hasUnread: true) {} }
                    HeaderToolbarItem { OpenInBrowserMenu(url: CourseEvaluations.entryURL) }
                }
            window.rootViewController = UIHostingController(rootView: NavigationStack(path: .constant(isEmbedded ? [0] : [])) {
                if isEmbedded {
                    Text("More").navigationDestination(for: Int.self) { _ in home }
                } else {
                    home
                }
            })
            window.makeKeyAndVisible()
            defer { window.isHidden = true }
            let top = { MoreScreen.top(in: window) }
            try await waitUntil { top().contains { $0.accessibilityLabel == greeting } }
            try await Task.sleep(for: .milliseconds(500))
            window.saveSnapshot(as: "long-greeting-\(greeting.count)-\(Int(width))-\(look.rawValue)\(isEmbedded ? "-embedded" : "")")

            let heading = try #require(top().first { $0.accessibilityLabel == greeting }).accessibilityFrame
            let trailing = top().filter { $0.accessibilityFrame.minX > heading.minX }
            #expect(
                trailing.contains { $0.accessibilityLabel == String(localized: "inbox_title") },
                "\(trailing.map(\.accessibilityLabel))"
            )
            for item in trailing {
                #expect(heading.maxX <= item.accessibilityFrame.minX, "\(heading) runs into \(item.accessibilityFrame)")
            }
            #expect(heading.minX >= 0 && heading.height > 25, "\(heading) is one line")
        }
    }

    @Test("a More row of a feature that is a tab switches to that tab, and any other row is pushed in More")
    func rowsOfTabsSwitchTabs() async throws {
        try await withAccessibilityAutomation {
            let path = MoreScreen.Path()
            var shownTabs: [AppFeature] = []
            let window = try MoreScreen.window(
                path: path, width: 402, height: 874, settings: EmptyView(), feature: Text("Page"),
                tabs: [.gpa], showTab: { shownTabs.append($0) }
            )
            window.makeKeyAndVisible()
            defer { window.isHidden = true }

            try await waitUntil { accessibilityElement(labeled: AppFeature.gpa.displayName, in: window) != nil }
            #expect(try #require(accessibilityElement(labeled: AppFeature.gpa.displayName, in: window)).accessibilityActivate())
            try await waitUntil { shownTabs == [.gpa] }
            #expect(path.value.isEmpty)

            try await waitUntil { accessibilityElement(labeled: AppFeature.courseEvaluation.displayName, in: window) != nil }
            #expect(try #require(accessibilityElement(labeled: AppFeature.courseEvaluation.displayName, in: window)).accessibilityActivate())
            try await waitUntil { path.value.count == 1 }
            #expect(shownTabs == [.gpa])
        }
    }

    @Observable
    final class Account { var isSignedIn = true }

    private struct Rows: View {
        let account: Account

        var body: some View {
            Group {
                if account.isSignedIn { List { Text("Row") }.rowsSwipeRight() } else { Text("Sign in") }
            }
            .navigationDestination(for: String.self) { Text($0).hidesBackButtonKeepingSwipeBack() }
        }
    }

    @Test("a list whose rows swipe right turns the swipe back from anywhere off while it shows, and on for the page it opens")
    func rowsTakeTheSwipe() async throws {
        guard #available(iOS 26, *) else { return }
        let path = MoreScreen.Path()
        let account = Account()
        let window = try MoreScreen.window(path: path, width: 402, height: 874, settings: EmptyView(), feature: Rows(account: account))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let shows = { (pages: Int, swipesBack: Bool) in
            (window.rootViewController.map(MoreScreen.stacks) ?? []).contains {
                $0.viewControllers.count == pages && $0.transitionCoordinator == nil
                    && $0.interactiveContentPopGestureRecognizer?.isEnabled == swipesBack
            }
        }

        try await waitUntil { shows(1, true) }
        path.value.append(AppFeature.announcements)
        try await waitUntil { shows(2, false) }
        path.value.append("Bulletin")
        try await waitUntil { shows(3, true) }
        path.value.removeLast()
        try await waitUntil { shows(2, false) }
        account.isSignedIn = false
        try await waitUntil { shows(2, true) }
        account.isSignedIn = true
        try await waitUntil { shows(2, false) }
        path.value.removeLast()
        try await waitUntil { shows(1, true) }
    }

    @Test("feature pages pushed from More keep iOS 26's swipe from anywhere, stacked or reopened, and give it back once gone")
    func contentSwipeOnFeaturePages() async throws {
        guard #available(iOS 26, *) else { return }
        let path = MoreScreen.Path()
        let window = try MoreScreen.window(path: path, width: 375, height: 812, settings: EmptyView(), feature: Text("Page"))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let root = try #require(window.rootViewController)
        try await waitUntil { !MoreScreen.stacks(in: root).isEmpty }
        let stack = try #require(MoreScreen.stacks(in: root).first)
        let swipe = try #require(stack.interactiveContentPopGestureRecognizer)
        let system = try #require(swipe.delegate)
        // The system delegate refuses every touch through this callback while the back button is hidden.
        let refusesTouches = NSSelectorFromString("_gestureRecognizer:shouldReceiveEvent:")
        #expect(system.responds(to: refusesTouches))
        func kept() -> Bool { swipe.delegate !== system && swipe.delegate?.responds(to: refusesTouches) == false }

        path.value.append(AppFeature.courseEvaluation)
        try await waitUntil { stack.viewControllers.count == 2 && kept() }
        path.value.append(AppFeature.gpa)
        try await waitUntil { stack.viewControllers.count == 3 }
        try await Task.sleep(for: .milliseconds(600))
        #expect(kept())
        path.value.removeLast()
        try await waitUntil { stack.viewControllers.count == 2 }
        try await Task.sleep(for: .milliseconds(600))
        #expect(kept())
        path.value.removeLast()
        try await waitUntil { stack.viewControllers.count == 1 && swipe.delegate === system }

        path.value.append(AppFeature.courseEvaluation)
        try await waitUntil { stack.viewControllers.count == 2 && kept() }
    }
}
#endif
