#if os(iOS)
import Foundation
import os

/// The read marks made in one folder that the server has not taken yet.
nonisolated struct MailSeenMarks: Codable, Equatable, Sendable {
    let folder: String
    let uidValidity: UInt32
    var seen: [UInt32: Bool] = [:]

    func uids(marked isSeen: Bool) -> [UInt32] { seen.filter { $0.value == isSeen }.keys.sorted() }
}

/// Read marks made on this device, kept until the server takes them. Every connection sends them
/// before its own request (`MailPageSession`, `MailChecker`), and one that cannot fails that request
/// too, so nothing read from the server is older than a mark that waited.
nonisolated final class MailSeenQueue: Sendable {
    static let shared = MailSeenQueue(prefs: MailSettingsStore.shared)

    /// Told what changes on screen for marks the server refused, whichever connection sent them.
    @MainActor var onRefused: (([MailboxEvents.Event]) -> Void)?

    private let prefs: any MailPreferences
    private let sending = AsyncSerialLock()
    private let lock = NSLock()

    init(prefs: any MailPreferences) {
        self.prefs = prefs
    }

    var isEmpty: Bool { prefs.seenMarks.isEmpty }

    func mark(_ isSeen: Bool, folder: String, uidValidity: UInt32, uids: [UInt32], for signIn: SignIn) {
        change(folder, uidValidity, for: signIn) { seen in
            for uid in uids { seen[uid] = isSeen }
        }
    }

    func applied(to summaries: [MailSummary], folder: String, uidValidity: UInt32) -> [MailSummary] {
        guard let marks = prefs.seenMarks.first(where: { $0.folder == folder && $0.uidValidity == uidValidity }) else {
            return summaries
        }
        return summaries.map { summary in
            var summary = summary
            summary.isSeen = marks.seen[summary.uid] ?? summary.isSeen
            return summary
        }
    }

    func applied(to page: MailFolderPage) -> MailFolderPage {
        var page = page
        page.summaries = applied(to: page.summaries, folder: page.folder, uidValidity: page.uidValidity)
        return page
    }

    /// Sends every mark that waits, or none while another connection sends them and this one does
    /// not wait. A mark the server refuses is dropped, as it would refuse it again.
    func send(using client: any MailClient, for signIn: SignIn, waitsForOthers: Bool = true) async throws {
        guard !isEmpty else { return }
        if waitsForOthers {
            await sending.acquire()
        } else if await !sending.acquireIfFree() {
            return
        }
        do {
            for marks in prefs.seenMarks {
                try await send(true, marks, using: client, for: signIn)
                try await send(false, marks, using: client, for: signIn)
            }
            await sending.release()
        } catch {
            await sending.release()
            throw error
        }
    }

    private func send(_ isSeen: Bool, _ marks: MailSeenMarks, using client: any MailClient, for signIn: SignIn) async throws {
        let all = marks.uids(marked: isSeen)
        for start in stride(from: 0, to: all.count, by: MailConstants.seenMarksPerCommand) where signIn.isCurrent {
            let uids = Array(all[start..<min(start + MailConstants.seenMarksPerCommand, all.count)])
            var refused: [MailboxEvents.Event] = []
            do {
                try await client.setFlag(.seen, on: isSeen, folder: marks.folder, uids: uids, expectedUIDValidity: marks.uidValidity)
            } catch where Task.isCancelled || MailErrorClass(error)?.endsTheRun == true {
                throw error
            } catch MailClientError.folderChanged {
                refused = [.folderChanged(marks.folder)]
            } catch {
                AppLogger.mail.error("Read marks refused: \(String(describing: error), privacy: .private)")
                refused = try await held(uids, wanted: isSeen, in: marks, client: client)
            }
            forget(uids, marked: isSeen, in: marks, for: signIn)
            if !refused.isEmpty, signIn.isCurrent { await onRefused?(refused) }
        }
    }

    /// What the server holds for marks it refused. It throws when the connection answers nothing
    /// else either, which says nothing about the marks.
    private func held(
        _ uids: [UInt32], wanted isSeen: Bool, in marks: MailSeenMarks, client: any MailClient
    ) async throws -> [MailboxEvents.Event] {
        let read = try? await client.summaries(folder: marks.folder, uids: uids, expectedUIDValidity: marks.uidValidity)
        if read == nil { _ = try await client.status(folder: MailConstants.inbox) }
        let seen = Dictionary((read ?? []).map { ($0.uid, $0.isSeen) }) { $1 }
        return uids.map { .seen(folder: marks.folder, uid: $0, isSeen: seen[$0] ?? !isSeen) }
    }

    /// A mark changed again while it was sent stays.
    private func forget(_ uids: [UInt32], marked isSeen: Bool, in marks: MailSeenMarks, for signIn: SignIn) {
        change(marks.folder, marks.uidValidity, for: signIn) { seen in
            for uid in uids where seen[uid] == isSeen { seen[uid] = nil }
        }
    }

    private func change(_ folder: String, _ uidValidity: UInt32, for signIn: SignIn, _ edit: (inout [UInt32: Bool]) -> Void) {
        lock.withLock {
            var all = prefs.seenMarks
            let index = all.firstIndex { $0.folder == folder && $0.uidValidity == uidValidity } ?? all.endIndex
            if index == all.endIndex { all.append(MailSeenMarks(folder: folder, uidValidity: uidValidity)) }
            edit(&all[index].seen)
            if all[index].seen.isEmpty { all.remove(at: index) }
            prefs.change(for: signIn) { $0.seenMarks = all }
        }
    }
}
#endif
