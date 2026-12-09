import Defaults
import Foundation

/// The device's copy of a stamped document that is itself what the app shows: saved under one
/// account key, with a second for the mark of a change the server has not taken. Each change is
/// stamped, saved for the sign-in it was made in, and handed to the sync through `onChange`.
@MainActor
@Observable
final class StampedDocumentBox<Document: StampedDocument>: StampedDocumentStore {
    private(set) var document: Document
    /// Runs after each change made on this device.
    @ObservationIgnored var onChange: (@MainActor () -> Void)?
    /// Runs after the document changed for any reason: a change here, one taken from the server,
    /// the account's end.
    @ObservationIgnored var onSave: (@MainActor () -> Void)?
    @ObservationIgnored private let saved: AccountKey<Data?>
    @ObservationIgnored private let unsent: AccountKey<Bool>
    @ObservationIgnored private let now: () -> Date

    init(saved: AccountKey<Data?>, unsent: AccountKey<Bool>, now: @escaping () -> Date = { Date() }) {
        self.saved = saved
        self.unsent = unsent
        self.now = now
        document = Defaults[saved].map(Document.init(json:)) ?? Document()
    }

    var hasUnsentChanges: Bool { Defaults[unsent] }

    /// Reads the saved document again, after its keys were reset.
    func reload() {
        document = Defaults[saved].map(Document.init(json:)) ?? Document()
        onSave?()
    }

    func change(for signIn: SignIn, _ edit: (inout Document, DocumentStamp) -> Void) {
        guard signIn.isCurrent else { return }
        var next = document
        edit(&next, document.stamp(at: now()))
        guard next != document else { return }
        if !signIn.isDemo { Defaults[unsent, for: signIn] = true }
        save(next, for: signIn)
        onChange?()
    }

    func adopt(_ synced: Document, for signIn: SignIn) {
        guard signIn.isCurrent else { return }
        let merged = Document.merged(local: document, server: synced)
        let kept = merged.kept(over: document)
        if kept != document { save(kept, for: signIn) }
        if merged == synced { Defaults[unsent, for: signIn] = false }
    }

    private func save(_ next: Document, for signIn: SignIn) {
        Defaults[saved, for: signIn] = next.json()
        document = next
        onSave?()
    }
}
