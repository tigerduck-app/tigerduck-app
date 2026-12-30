import Defaults
import SwiftUI

/// The order of the pen pals page, apart from the class table list's.
@MainActor
final class PenPalsPageOrder: AccountScoped {
    static let shared = PenPalsPageOrder()

    let box: StampedDocumentBox<PenPalsPageDocument>

    init(now: @escaping () -> Date = { Date() }) {
        box = StampedDocumentBox(saved: .penPalsPageDocument, unsent: .penPalsPagePushPending, now: now)
    }

    static func forgetAccount(in storage: AccountStorage) {
        shared.forget()
    }

    func forget() {
        Defaults.reset(.penPalsPageDocument, .penPalsPagePushPending)
        box.reload()
    }

    /// The pen pals among `people`; ones never moved come last, by the time they paired.
    func penPals(in people: [ImportedPerson]) -> [ImportedPerson] {
        let penPals = people.filter { $0.penPal != nil }
        let byKey = Dictionary(penPals.map { (PenPalsDocument.key($0.id), $0) }, uniquingKeysWith: { first, _ in first })
        let ids = PenPalsDocument.byPairing(penPals)
        return (box.document.order?.ordering(ids) ?? ids).compactMap { byKey[$0] }
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int, in people: [ImportedPerson], for signIn: SignIn) {
        let shown = penPals(in: people).map { PenPalsDocument.key($0.id) }
        var moved = shown
        moved.move(fromOffsets: source, toOffset: destination)
        guard moved != shown else { return }
        box.change(for: signIn) { $0.order = .order(moved, insteadOf: $0.order, at: $1) }
    }
}
