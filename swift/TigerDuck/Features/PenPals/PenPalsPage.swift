import SwiftUI

/// The pages the pen pals page opens.
nonisolated enum PenPalsPage: Hashable, Sendable {
    case requests, blocked
    case penPal(UUID)

    /// The page of the pen pal with `id`; nil once the pairing has ended.
    static func penPal(_ id: UUID, among people: [ImportedPerson]) -> PenPalsPage? {
        people.contains { $0.id == id } ? .penPal(id) : nil
    }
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
