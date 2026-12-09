import Defaults
import Foundation

/// The account's `pen_pals` document as this device holds it: the nicknames, sections and order
/// the class table list shows its pen pals with, and the student's own nickname. An edit of the
/// list is stamped here and handed to the sync through `onChange`; an answer from the server is
/// applied to the list.
@MainActor
@Observable
final class PenPalPreferences: AccountScoped, StampedDocumentStore {
    static let shared = PenPalPreferences()

    private(set) var stored: PenPalsDocument
    /// Runs after each change made on this device.
    @ObservationIgnored var onChange: (@MainActor () -> Void)?
    @ObservationIgnored private let list: ImportedClassTableStore
    @ObservationIgnored private let now: () -> Date

    init(list: ImportedClassTableStore = .shared, now: @escaping () -> Date = { Date() }) {
        self.list = list
        self.now = now
        stored = Defaults[.penPalsDocument].map(PenPalsDocument.init(json:)) ?? PenPalsDocument()
    }

    static func forgetAccount(in storage: AccountStorage) {
        shared.forget()
    }

    func forget() {
        Defaults.reset(.penPalsDocument, .penPalsDocumentPushPending)
        stored = PenPalsDocument()
    }

    /// What the sync sends: the entries of the pen pals the list holds, which are the pairings the
    /// backend last listed.
    var document: PenPalsDocument {
        stored.keepingEntries(of: Set(list.people.filter { $0.penPal != nil }.map { PenPalsDocument.key($0.id) }))
    }

    var hasUnsentChanges: Bool { Defaults[.penPalsDocumentPushPending] }

    var ownNickname: String { stored.ownNickname?.value ?? "" }

    func setOwnNickname(_ nickname: String, for signIn: SignIn) {
        change(for: signIn) { $0.setOwnNickname(nickname, at: $1) }
    }

    /// Stamps what the list's pen pals now show that the document does not say.
    func recordList(for signIn: SignIn) {
        change(for: signIn) { $0.record(list.people, at: $1) }
    }

    func adopt(_ synced: PenPalsDocument, for signIn: SignIn) {
        guard signIn.isCurrent else { return }
        let merged = PenPalsDocument.merged(local: document, server: synced)
        if merged != stored { save(merged, for: signIn) }
        if merged == synced { Defaults[.penPalsDocumentPushPending, for: signIn] = false }
        applyToList(for: signIn)
    }

    /// Gives the list's pen pals the nicknames, sections and order of the document, as after the
    /// list took in a pen pal the document already describes.
    func applyToList(for signIn: SignIn) {
        let shown = stored.applied(to: list.people)
        let shape = { (people: [ImportedPerson]) in people.map { [$0.id.uuidString, $0.nickname, $0.placement.rawValue] } }
        if shape(shown) != shape(list.people) { list.update(for: signIn) { $0 = shown } }
    }

    private func change(for signIn: SignIn, _ edit: (inout PenPalsDocument, DocumentStamp) -> Void) {
        guard signIn.isCurrent else { return }
        var next = stored
        edit(&next, stored.stamp(at: now()))
        guard next != stored else { return }
        save(next, for: signIn)
        Defaults[.penPalsDocumentPushPending, for: signIn] = true
        onChange?()
    }

    private func save(_ next: PenPalsDocument, for signIn: SignIn) {
        Defaults[.penPalsDocument, for: signIn] = next.json()
        stored = next
    }
}

extension ImportedPerson {
    /// What a pen pal is called until the student names them.
    var defaultNickname: String {
        [penPal?.name, studentId].compactMap { $0 }.joined(separator: " ")
    }
}

extension PenPalsDocument {
    /// The pen pals' keys as a document without an order lists them: by the time they paired.
    private static func byPairing(_ penPals: [ImportedPerson]) -> [String] {
        let paired: [(key: String, at: Date)] = penPals.map { (key($0.id), $0.penPal?.pairedAt ?? .distantPast) }
        let sorted = paired.sorted { first, second in
            first.at == second.at ? first.key < second.key : first.at < second.at
        }
        return sorted.map(\.key)
    }

    /// Stamps the nickname and section of each pen pal in `people` that differ from the
    /// document's, and their order when it differs. The order keeps, after them, the pairings it
    /// lists that `people` lacks.
    mutating func record(_ people: [ImportedPerson], at stamp: DocumentStamp) {
        let penPals = people.filter { $0.penPal != nil }
        for person in penPals {
            setNickname(person.nickname == person.defaultNickname ? "" : person.nickname, of: person.id, at: stamp)
            setSection(person.placement.rawValue, of: person.id, at: stamp)
        }
        let ids = penPals.map { Self.key($0.id) }
        guard ordered(Self.byPairing(penPals)) != ids else { return }
        order = StampedValue(value: ids + (order?.value ?? []).filter { !ids.contains($0) }, at: stamp)
    }

    /// `people` with each pen pal's nickname and section from the document, and the pen pals in
    /// its order among themselves, the ones it does not list after them by the time they paired.
    /// An imported class table stays as and where it is.
    func applied(to people: [ImportedPerson]) -> [ImportedPerson] {
        let penPals = people.filter { $0.penPal != nil }.map { person in
            var person = person
            let entry = self.penPals[Self.key(person.id)]
            let nickname = entry?.nickname?.value ?? ""
            person.nickname = nickname.isEmpty ? person.defaultNickname : nickname
            if let placement = entry?.section.flatMap({ ImportedPerson.Placement(rawValue: $0.value) }) {
                person.placement = placement
            }
            return person
        }
        let byKey = Dictionary(penPals.map { (Self.key($0.id), $0) }, uniquingKeysWith: { first, _ in first })
        var inOrder = ordered(Self.byPairing(penPals)).compactMap { byKey[$0] }.makeIterator()
        return people.map { $0.penPal == nil ? $0 : inOrder.next() ?? $0 }
    }
}
