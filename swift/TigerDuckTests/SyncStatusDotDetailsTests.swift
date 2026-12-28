#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct SyncStatusDotDetailsTests {
    private static let name = "Test source"

    private static func popoverLabels(_ lastSynced: SyncStatusDot.LastSynced) async throws -> [String] {
        try await withAccessibilityAutomation {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 375, height: 667)
            let dot = SyncStatusDot(
                status: .failed, label: name, icon: "books.vertical.fill",
                text: SyncStatusDot.statusText(.failed), lastSynced: lastSynced
            )
            let host = UIHostingController(rootView: VStack { HStack { Spacer(); dot }; Spacer() })
            window.rootViewController = host
            window.makeKeyAndVisible()
            defer {
                host.dismiss(animated: false)
                window.isHidden = true
            }

            let status = SyncStatusDot.statusText(.failed)
            try await waitUntil { accessibilityElement(labeled: status, in: host.view) != nil }
            _ = try #require(accessibilityElement(labeled: status, in: host.view)).accessibilityActivate()
            try await waitUntil { host.presentedViewController != nil }
            let popover = try #require(host.presentedViewController?.view)
            try await waitUntil { accessibilityElement(labeled: name, in: popover) != nil }
            return labels(in: popover)
        }
    }

    @Test("a loading page's dot says it syncs, then reads its own text")
    func aLoadingPageReadsItsText() async throws {
        try await withAccessibilityAutomation {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 375, height: 667)
            let dot = SyncStatusDot(
                status: .ok, label: Self.name, icon: "envelope.fill", text: "20/61", isLoading: true, lastSynced: .hidden
            )
            let host = UIHostingController(rootView: dot)
            window.rootViewController = host
            window.makeKeyAndVisible()
            defer { window.isHidden = true }

            let label = "\(String(localized: "sync_status_syncing")), 20/61"
            try await waitUntil(timeout: .seconds(10)) { accessibilityElement(labeled: label, in: host.view) != nil }
        }
    }

    @Test("once a load ends the page's dot stays as a dot, then fades and goes")
    func aFinishedLoadFadesOut() async throws {
        try await withAccessibilityAutomation {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 375, height: 667)
            func page(isLoading: Bool) -> some View {
                NavigationStack {
                    Text(verbatim: "row").toolbar {
                        SyncStatusDot(
                            status: .ok, label: Self.name, icon: "envelope.fill", text: "answered", isLoading: isLoading,
                            lastSynced: .hidden
                        )
                    }
                }
            }
            let host = UIHostingController(rootView: page(isLoading: true))
            window.rootViewController = host
            window.makeKeyAndVisible()
            defer { window.isHidden = true }
            let syncing = "\(String(localized: "sync_status_syncing")), answered"
            try await waitUntil(timeout: .seconds(10)) { accessibilityElement(labeled: syncing, in: host.view) != nil }

            host.rootView = page(isLoading: false)
            try await waitUntil { accessibilityElement(labeled: "answered", in: host.view) != nil }
            try await waitUntil(timeout: .seconds(10)) { accessibilityElement(labeled: "answered", in: host.view) == nil }
        }
    }

    @Test("a page whose source answered, or was not asked yet, shows no dot", arguments: [ServerStatus.ok, .unknown])
    func anAnsweredPageShowsNothing(status: ServerStatus) async throws {
        try await withAccessibilityAutomation {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 375, height: 667)
            let text = SyncStatusDot.statusText(status)
            let dot = SyncStatusDot(status: status, label: Self.name, icon: "envelope.fill", text: text, lastSynced: .hidden)
            let host = UIHostingController(rootView: HStack { Text(verbatim: "beside"); dot })
            window.rootViewController = host
            window.makeKeyAndVisible()
            defer { window.isHidden = true }

            try await waitUntil { accessibilityElement(labeled: "beside", in: host.view) != nil }
            #expect(accessibilityElement(labeled: text, in: host.view) == nil)
        }
    }

    @Test("signed out, a page of the servers shows its dot while it is pulled and no longer")
    func signedOutAPullShows() async throws {
        try await withAccessibilityAutomation {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            let pull = PullRefresh()
            let page = NavigationStack {
                List { Text(verbatim: "row") }
                    .listStyle(.plain)
                    .pullToRefresh(pull) {}
                    .toolbar { SyncStatusDot(servers: [.moodle, .backend], lastSynced: .schoolData, pull: pull) }
            }
            let host = UIHostingController(rootView: page)
            window.rootViewController = host
            window.makeKeyAndVisible()
            defer { window.isHidden = true }
            var isShown: Bool { accessibilityElement(labeled: SyncStatusDot.statusText(.unknown), in: host.view) != nil }

            try await waitUntil { accessibilityElement(labeled: "row", in: host.view) != nil }
            #expect(!isShown)

            let start = CGPoint(x: window.bounds.midX, y: window.bounds.midY)
            let end = CGPoint(x: start.x, y: start.y + 70)
            let finger = try Finger(in: window)
            try finger.down(at: start)
            try await finger.slide(from: start, to: end, steps: 10)
            try await waitUntil { isShown }
            try finger.up(at: end)
            try await waitUntil { !isShown }
        }
    }

    private static func labels(in node: NSObject) -> [String] {
        var found = node.accessibilityLabel.map { [$0] } ?? []
        var children = node.accessibilityElements ?? []
        let count = node.accessibilityElementCount()
        if children.isEmpty, count != NSNotFound, count > 0 {
            children = (0..<count).compactMap { node.accessibilityElement(at: $0) }
        }
        if let view = node as? UIView { children += view.subviews }
        for case let child as NSObject in children {
            found += labels(in: child)
        }
        return found
    }

    @Test("a page's own last update shows its age")
    func aPageGivesItsOwnTime() async throws {
        let labels = try await Self.popoverLabels(.at(Date().addingTimeInterval(-5 * 3600)))

        #expect(labels.contains(String(localized: "sync_status_last_updated")))
        #expect(labels.contains(String(format: String(localized: "sync_status_hours_ago_short"), 5)))
    }

    @Test("a page whose data never arrived says so")
    func aPageThatNeverUpdatedSaysSo() async throws {
        let labels = try await Self.popoverLabels(.at(nil))

        #expect(labels.contains(String(localized: "sync_status_last_updated")))
        #expect(labels.contains(String(localized: "sync_status_never_updated")))
    }

    @Test("a page showing nothing it read has no last update")
    func aPageThatReadNothingHasNoRow() async throws {
        let labels = try await Self.popoverLabels(.hidden)

        #expect(labels.contains(Self.name))
        #expect(!labels.contains(String(localized: "sync_status_last_updated")))
    }
}
#endif
