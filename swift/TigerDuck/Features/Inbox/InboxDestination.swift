import SwiftUI

struct InboxLink: Hashable {
    var item: InboxItem.Content?
}

extension View {
    /// Opens the notifications page over the root page this is on, for its button and for a tapped banner.
    func inboxDestination<Page: View>(
        _ inbox: Binding<InboxLink?>, router: AppRouter, isSignedIn: Bool, @ViewBuilder page: @escaping (InboxLink) -> Page
    ) -> some View {
        modifier(InboxDestination(inbox: inbox, router: router, isSignedIn: isSignedIn, page: page))
    }
}

private struct InboxDestination<Page: View>: ViewModifier {
    @Binding var inbox: InboxLink?
    let router: AppRouter
    let isSignedIn: Bool
    let page: (InboxLink) -> Page

    @Environment(\.hostWindow) private var hostWindow
    @State private var isRootShown = false

    func body(content: Content) -> some View {
        content
            .navigationDestination(item: $inbox) { page($0) }
            .onDidAppear {
                isRootShown = true
                openLinked()
            }
            .onDisappear { isRootShown = false }
            .onChange(of: router.pendingDeepLink) { openLinked() }
    }

    /// SwiftUI updates no page that another one covers and drops one pushed while another closes, so
    /// the pages over the root close first, and the link is taken once it shows.
    private func openLinked() {
        guard case .inbox = router.pendingDeepLink else { return }
        hostWindow.closePresentations { _ in
            guard case .inbox(let item) = router.pendingDeepLink else { return }
            guard inbox == nil, isRootShown else { return inbox = nil }
            router.pendingDeepLink = nil
            if isSignedIn { inbox = InboxLink(item: item) }
        }
    }
}
