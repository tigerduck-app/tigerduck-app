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
}
