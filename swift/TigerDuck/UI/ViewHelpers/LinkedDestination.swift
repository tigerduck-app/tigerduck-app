import SwiftUI

extension View {
    /// Pushes `shown` over the page this is on, and what `read` finds in a pending deep link: nil
    /// for a link that is not this page's, and an inner nil for one to this page itself.
    func linkedDestination<Link: Hashable, Page: View>(
        _ shown: Binding<Link?>, router: AppRouter, isSignedIn: Bool, read: @escaping (DeepLink) -> Link??,
        @ViewBuilder page: @escaping (Link) -> Page
    ) -> some View {
        modifier(LinkedDestination(shown: shown, router: router, isSignedIn: isSignedIn, read: read, page: page))
    }
}

private struct LinkedDestination<Link: Hashable, Page: View>: ViewModifier {
    @Binding var shown: Link?
    let router: AppRouter
    let isSignedIn: Bool
    let read: (DeepLink) -> Link??
    let page: (Link) -> Page

    @Environment(\.hostWindow) private var hostWindow
    @State private var isRootShown = false

    private var pending: Link?? { router.pendingDeepLink.flatMap(read) }

    func body(content: Content) -> some View {
        content
            .navigationDestination(item: $shown) { page($0) }
            .onDidAppear {
                isRootShown = true
                openLinked()
            }
            .onDisappear { isRootShown = false }
            .onChange(of: router.pendingDeepLink) { openLinked() }
    }

    /// SwiftUI updates no page that another one covers and drops one pushed while another closes, so
    /// the pages over the root close first, and the link is taken once it shows. Closing a page also
    /// closes the sheet it presents, even one that must stay up, such as a report being sent.
    private func openLinked() {
        guard pending != nil else { return }
        guard shown == nil || !hostWindow.holdsPresentation else { return hostWindow.afterPresentations(openLinked) }
        hostWindow.closePresentations { _ in
            guard let link = pending else { return }
            guard shown == nil, isRootShown else { return shown = nil }
            router.pendingDeepLink = nil
            if isSignedIn { shown = link }
        }
    }
}
