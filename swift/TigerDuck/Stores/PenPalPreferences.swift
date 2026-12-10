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

    /// What the sync sends. With nothing unsent it sends no entry, so an entry the backend dropped
    /// from a write, as it does for a pairing that ended, is not sent again after every read.
    var document: PenPalsDocument {
        guard hasUnsentChanges else { return stored.keepingEntries(of: []) }
        return stored.keepingEntries(of: Set(list.people.filter { $0.penPal != nil }.map { PenPalsDocument.key($0.id) }))
    }

    var hasUnsentChanges: Bool { Defaults[.penPalsDocumentPushPending] }

    var ownNickname: String { stored.ownNickname?.value ?? "" }

    func ownName(or studentId: String) -> String { ownNickname.isEmpty ? studentId : ownNickname }

    func tableName(of person: ImportedPerson?, studentId: String?) -> String? {
        person?.nickname ?? studentId.map(ownName(or:))
    }

    func setOwnNickname(_ nickname: String, for signIn: SignIn) {
        change(for: signIn) { $0.setOwnNickname(nickname, at: $1) }
    }

    func recordList(for signIn: SignIn) {
        change(for: signIn) { $0.record(list.people, at: $1) }
    }

    /// An imported class table that became the pen pal `people` holds under one of `ids` keeps
    /// its nickname, section and place, stamped at the time they paired: what another device
    /// chose for the pen pal since then is newer and wins the merge.
    func keepImports(_ ids: [UUID], in people: [ImportedPerson], for signIn: SignIn) {
        change(for: signIn) { document, _ in
            for person in people where ids.contains(person.id) {
                guard let pairedAt = person.penPal?.pairedAt else { continue }
                let stamp = DocumentStamp(pairedAt)
                let entry = document.penPals[PenPalsDocument.key(person.id)]
                if entry?.nickname == nil {
                    document.setNickname(person.nickname == person.defaultNickname ? "" : person.nickname, of: person.id, at: stamp)
                }
                if entry?.section == nil { document.setSection(person.placement.rawValue, of: person.id, at: stamp) }
                if (document.order?.at.date ?? .distantPast) < stamp.date { document.recordOrder(people, at: stamp) }
            }
        }
    }

    /// A document the list could not be saved with is not kept either: the next rename or move
    /// would stamp the list's older values as new edits over it.
    func adopt(_ synced: PenPalsDocument, for signIn: SignIn) {
        guard signIn.isCurrent else { return }
        let merged = PenPalsDocument.merged(local: document, server: synced)
        let shown = merged.applied(to: list.people)
        let shape = { (people: [ImportedPerson]) in people.map { [$0.id.uuidString, $0.nickname, $0.placement.rawValue] } }
        guard shape(shown) == shape(list.people) || list.update(for: signIn, { $0 = shown }) == .saved else { return }
        if merged != stored { save(merged, for: signIn) }
        if merged == synced { Defaults[.penPalsDocumentPushPending, for: signIn] = false }
    }

    private func change(for signIn: SignIn, _ edit: (inout PenPalsDocument, DocumentStamp) -> Void) {
        guard signIn.isCurrent else { return }
        var next = stored
        edit(&next, stored.stamp(at: now()))
        guard next != stored else { return }
        save(next, for: signIn)
        if !signIn.isDemo { Defaults[.penPalsDocumentPushPending, for: signIn] = true }
        onChange?()
    }

    private func save(_ next: PenPalsDocument, for signIn: SignIn) {
        Defaults[.penPalsDocument, for: signIn] = next.json()
        stored = next
    }
}

extension ImportedPerson {
    /// What a pen pal is called until the student names them.
    var defaultNickname: String { PenPalStudent.defaultNickname(name: penPal?.name, studentId: studentId) }
}

extension PenPalsDocument {
    /// A document without an order lists pen pals by the time they paired, on every device.
    private static func byPairing(_ penPals: [ImportedPerson]) -> [String] {
        let paired: [(key: String, at: Date)] = penPals.map { (key($0.id), $0.penPal?.pairedAt ?? .distantPast) }
        let sorted = paired.sorted { first, second in
            first.at == second.at ? first.key < second.key : first.at < second.at
        }
        return sorted.map(\.key)
    }

    /// A new order keeps the pairings `people` lacks, which another device of the student may hold.
    mutating func record(_ people: [ImportedPerson], at stamp: DocumentStamp) {
        for person in people where person.penPal != nil {
            setNickname(person.nickname == person.defaultNickname ? "" : person.nickname, of: person.id, at: stamp)
            setSection(person.placement.rawValue, of: person.id, at: stamp)
        }
        recordOrder(people, at: stamp)
    }

    mutating func recordOrder(_ people: [ImportedPerson], at stamp: DocumentStamp) {
        let penPals = people.filter { $0.penPal != nil }
        let ids = penPals.map { Self.key($0.id) }
        guard ordered(Self.byPairing(penPals)) != ids else { return }
        order = StampedValue(value: ids + (order?.value ?? []).filter { !ids.contains($0) }, at: stamp)
    }

    /// The document orders pen pals among themselves; an imported class table stays where it is.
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
