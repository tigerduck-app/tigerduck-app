import SwiftUI

/// The pages the pen pals page opens.
nonisolated enum PenPalsPage: Hashable, Sendable {
    case requests, blocked
    case penPal(UUID)
}

struct PenPalsPageView: View {
    let page: PenPalsPage
    let signIn: SignIn
    let pictures: PenPalPictures

    var body: some View {
        MoreFeatureDestination {
            switch page {
            case .requests: PenPalRequestsView(signIn: signIn)
            case .blocked: PenPalBlockedView(model: PenPalBlocks(signIn: signIn))
            case .penPal(let id): PenPalPage(store: .shared, id: id)
            }
        }
        .environment(pictures)
    }
}
