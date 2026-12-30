#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct InboxDestinationTests {
    private static let first = InboxItem.Content.announcement(discussionId: 1)
    private static let second = InboxItem.Content.graded(assignmentId: 2, cmId: 20)

    private struct Page: View {
        @State var opening: InboxItem.Content?
        let note: (InboxItem.Content?) -> Void
        @State private var opened: InboxItem.Content?

        var body: some View {
            Text("Inbox")
                .onDidAppear {
                    note(opening)
                    (opened, opening) = (opening, nil)
                }
                .navigationDestination(item: $opened) { Text("\($0)") }
        }
    }

    private struct Root: View {
        let router: AppRouter
        let isSignedIn: Bool
        let note: (InboxItem.Content?) -> Void
        @State private var inbox: InboxLink?

        var body: some View {
            NavigationStack {
                Text("Home").inboxDestination($inbox, router: router, isSignedIn: isSignedIn) {
                    Page(opening: $0.item, note: note)
                }
            }
        }
    }

    @MainActor
    private final class Screen {
        let router = AppRouter()
        let window: UIWindow
        private(set) var appeared: [InboxItem.Content?] = []

        init(isSignedIn: Bool = true) throws {
            window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
            window.rootViewController = UIHostingController(
                rootView: Root(router: router, isSignedIn: isSignedIn) { [weak self] in self?.appeared.append($0) }
            )
            window.makeKeyAndVisible()
        }

        func shows(_ pages: Int) -> Bool {
            (window.rootViewController.map(MoreScreen.stacks) ?? []).contains {
                $0.viewControllers.count == pages && $0.transitionCoordinator == nil
            }
        }
    }

    @Test("a tapped banner opens its item from Home, over another item, and over the list")
    func opens() async throws {
        let screen = try Screen()
        defer { screen.window.isHidden = true }
        try await waitUntil { screen.shows(1) }

        screen.router.pendingDeepLink = .inbox(Self.first)
        try await waitUntil { screen.shows(3) }
        #expect(screen.appeared == [Self.first])

        screen.router.pendingDeepLink = .inbox(Self.second)
        try await waitUntil { screen.appeared.count == 2 && screen.shows(3) }
        #expect(screen.appeared == [Self.first, Self.second])

        screen.router.pendingDeepLink = .inbox(nil)
        try await waitUntil { screen.appeared.count == 3 && screen.shows(2) }
        screen.router.pendingDeepLink = .inbox(nil)
        try await waitUntil { screen.appeared.count == 4 && screen.shows(2) }
        #expect(screen.appeared == [Self.first, Self.second, nil, nil])
        #expect(screen.router.pendingDeepLink == nil)
    }

    @Test("a banner tapped after signing out opens nothing, and nothing at the next sign-in")
    func signedOut() async throws {
        let screen = try Screen(isSignedIn: false)
        defer { screen.window.isHidden = true }
        try await waitUntil { screen.shows(1) }
        screen.router.pendingDeepLink = .inbox(Self.first)
        try await waitUntil { screen.router.pendingDeepLink == nil }
        #expect(screen.shows(1))
    }
}
#endif
