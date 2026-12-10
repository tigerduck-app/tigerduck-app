import Foundation

/// When a value of a settings document was set: the text as written, which a write sends back
/// unchanged, and its date.
nonisolated struct DocumentStamp: Equatable, Sendable {
    let text: String
    let date: Date

    init?(_ text: String) {
        guard let date = FullSyncRunner.backendDate(text) else { return nil }
        self.text = text
        self.date = date
    }

    /// `date` in the format of the app's other sync stamps, to the millisecond.
    init(_ date: Date) {
        text = TigerDuckDateFormatters.withFractional.string(from: date)
        self.date = FullSyncRunner.backendDate(text) ?? date
    }

    /// The stamp of an edit made at `now` to a document whose values were set at `dates`: `now`,
    /// or 1 ms after the latest of them when that is later, so that a value another device
    /// stamped ahead by a wrong clock cannot outlast the edits made after it.
    static func after(_ dates: [Date?], at now: Date) -> DocumentStamp {
        guard let latest = dates.compactMap({ $0 }).max() else { return DocumentStamp(now) }
        return DocumentStamp(max(now, latest.addingTimeInterval(0.001)))
    }
}

nonisolated struct StampedValue<Value: Equatable & Sendable>: Equatable, Sendable {
    var value: Value
    var at: DocumentStamp

    /// The side that set its value later; a tie keeps the server's.
    static func later(_ local: Self?, _ server: Self?) -> Self? {
        guard let local, let server else { return local ?? server }
        return local.at.date > server.at.date ? local : server
    }
}

/// A settings document whose values each carry the time they were set, so that a push and a pull
/// are one step: the device's copy and the server's are merged value by value.
/// See docs/decisions/0030-club-subscriptions-document.md.
nonisolated protocol StampedDocument: Equatable, Sendable {
    static var namespace: String { get }
    init()
    /// A value another writer left unreadable, or without its time, reads as absent.
    init(json: Data)
    func json() -> Data
    /// The stamp of an edit made at `now`, later than every value the document holds.
    func stamp(at now: Date) -> DocumentStamp
    static func merged(local: Self, server: Self) -> Self
    /// What the device keeps of the merged document: a value this build cannot use gives way to
    /// `own`'s, the one the device held.
    func kept(over own: Self) -> Self
    /// The document without the values its own rule has expired by `now`. A write leaves them
    /// out, and nothing is written for them alone: two devices that disagree on the date would
    /// otherwise write one in and out of the document in turn.
    func unexpired(at now: Date) -> Self
}

nonisolated extension StampedDocument {
    func kept(over own: Self) -> Self { self }

    func unexpired(at now: Date) -> Self { self }
}

/// A stamped value's wire form, `{"value": true, "at": "2026-12-09T02:00:00.000Z"}`.
nonisolated struct StampedWire<Value: Codable & Equatable & Sendable>: Codable {
    var value: Value
    var at: String

    init(_ stamped: StampedValue<Value>) {
        value = stamped.value
        at = stamped.at.text
    }

    var stamped: StampedValue<Value>? {
        DocumentStamp(at).map { StampedValue(value: value, at: $0) }
    }
}

nonisolated enum StampedDocumentSync {
    enum SyncError: Error, Equatable {
        case conflictNotResolved
    }

    /// The document the server holds once the merge is on it, or nil when `mayWrite` turned false
    /// before a write. `stored` is a snapshot's copy, or nil to read the server's. A 409 is merged
    /// once more with the newer copy it carries.
    static func sync<Document: StampedDocument>(
        local: Document,
        client: SettingsDocumentClient,
        stored: SettingsDocument?,
        now: Date = Date(),
        mayWrite: () -> Bool
    ) async throws -> Document? {
        var current = if let stored { stored } else { try await client.read(namespace: Document.namespace) }
        for _ in 0...1 {
            var existing: [String: Any] = [:]
            var mode = SettingsWriteMode.create
            var server = Document()
            if case .stored(let document, let revision) = current {
                existing = SettingsDocument.object(from: document)
                mode = .replace(revision: revision)
                server = Document(json: document)
            }
            let all = Document.merged(local: local, server: server)
            let merged = all.unexpired(at: now)
            if merged == server.unexpired(at: now) { return merged }
            guard mayWrite() else { return nil }
            let update = SettingsDocument.object(from: merged.json())
            let written = SettingsDocument.removing(
                SettingsDocument.object(from: all.json()), notIn: update, from: SettingsDocument.merging(update, into: existing)
            )
            let body = try JSONSerialization.data(withJSONObject: written, options: [.sortedKeys])
            switch try await client.write(namespace: Document.namespace, document: body, mode: mode) {
            case .written:
                return merged
            case .conflict(let document, let revision):
                current = .stored(document: document, revision: revision)
            }
        }
        throw SyncError.conflictNotResolved
    }
}

/// The device's copy of a stamped document, as its syncer reads and updates it.
@MainActor
protocol StampedDocumentStore: AnyObject {
    associatedtype Document: StampedDocument
    var document: Document { get }
    /// Whether a change made here has yet to reach the server.
    var hasUnsentChanges: Bool { get }
    /// Takes the document as the server now holds it. A change made here since the sync read the
    /// device's copy is stamped later and stays; once the two agree, nothing is left to send.
    func adopt(_ synced: Document, for signIn: SignIn)
}
