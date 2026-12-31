import SwiftUI

struct InboxLink: Hashable {
    var item: InboxItem.Content?
}

extension View {
    /// Opens the notifications page over the root page this is on, for its button and for a tapped banner.
    func inboxDestination<Page: View>(
        _ inbox: Binding<InboxLink?>, router: AppRouter, isSignedIn: Bool, @ViewBuilder page: @escaping (InboxLink) -> Page
    ) -> some View {
        linkedDestination(inbox, router: router, isSignedIn: isSignedIn, read: { link in
            guard case .inbox(let item) = link else { return nil }
            return InboxLink(item: item)
        }, page: page)
    }

    func uncoversForInbox(router: AppRouter, uncover: @escaping () -> Void) -> some View {
        modifier(InboxUncovering(router: router, uncover: uncover))
    }
}

private struct InboxUncovering: ViewModifier {
    let router: AppRouter
    let uncover: () -> Void

    @Environment(\.hostWindow) private var hostWindow

    func body(content: Content) -> some View {
        content.onChange(of: router.pendingDeepLink, initial: true) { uncoverForInbox() }
    }

    private func uncoverForInbox() {
        guard case .inbox = router.pendingDeepLink else { return }
        guard !hostWindow.holdsPresentation else { return hostWindow.afterPresentations(uncoverForInbox) }
        uncover()
    }
}
