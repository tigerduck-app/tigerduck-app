#if os(iOS)
import Foundation
import os

/// The read marks made in one folder that the server has not taken yet.
nonisolated struct MailSeenMarks: Codable, Equatable, Sendable {
    let folder: String
    let uidValidity: UInt32
    var seen: [UInt32: Bool] = [:]

    func uids(marked isSeen: Bool) -> [UInt32] { seen.filter { $0.value == isSeen }.keys.sorted() }

    func applied(to summaries: [MailSummary]) -> [MailSummary] {
        summaries.map { summary in
            var summary = summary
            summary.isSeen = seen[summary.uid] ?? summary.isSeen
            return summary
        }
    }
}

/// Read marks made on this device, kept until the server takes them. Every connection sends them
/// before its own request (`MailPageSession`, `MailChecker`), so what it reads already has them.
nonisolated final class MailSeenQueue: Sendable {
    static let shared = MailSeenQueue(prefs: MailSettingsStore.shared)

    /// Told what changes on screen for marks the server refused, whichever connection sent them.
    @MainActor var onRefused: (([MailboxEvents.Event]) -> Void)?

    private let prefs: any MailPreferences
    private let sending = AsyncSerialLock()
    private static let writing = NSLock()

    init(prefs: any MailPreferences) {
        self.prefs = prefs
    }

    var isEmpty: Bool { prefs.seenMarks.isEmpty }

    static func forgetAll(in prefs: any MailPreferences, for signIn: SignIn) {
        writing.withLock { prefs.change(for: signIn) { $0.seenMarks = [] } }
    }

    func mark(_ isSeen: Bool, folder: String, uidValidity: UInt32, uids: [UInt32], for signIn: SignIn) {
        change(folder, uidValidity, for: signIn) { seen in
            for uid in uids { seen[uid] = isSeen }
        }
    }

    func applied(to summaries: [MailSummary], folder: String, uidValidity: UInt32) -> [MailSummary] {
        waiting(in: folder, uidValidity: uidValidity).applied(to: summaries)
    }

    func waiting(in folder: String, uidValidity: UInt32) -> MailSeenMarks {
        prefs.seenMarks.first { $0.folder == folder && $0.uidValidity == uidValidity }
            ?? MailSeenMarks(folder: folder, uidValidity: uidValidity)
    }

    func applied(to page: MailFolderPage) -> MailFolderPage {
        var page = page
        page.summaries = applied(to: page.summaries, folder: page.folder, uidValidity: page.uidValidity)
        return page
    }

    func applied(to detail: MailMessageDetail, folder: String, uidValidity: UInt32) -> MailMessageDetail {
        var detail = detail
        detail.summary = applied(to: [detail.summary], folder: folder, uidValidity: uidValidity)[0]
        return detail
    }

    /// Sends every mark that waits, or none while another connection sends them and this one does
    /// not wait. A mark the server refuses is dropped, as it would refuse it again. Only a refused
    /// password or a cancellation throws: marks the server cannot take now never fail the request.
    func send(using client: any MailClient, for signIn: SignIn, waitsForOthers: Bool = true) async throws {
        guard !isEmpty else { return }
        if waitsForOthers {
            await sending.acquire()
        } else if await !sending.acquireIfFree() {
            return
        }
        do {
            for marks in prefs.seenMarks {
                guard try await send(true, marks, using: client, for: signIn),
                      try await send(false, marks, using: client, for: signIn) else { break }
            }
            await sending.release()
        } catch {
            await sending.release()
            throw error
        }
    }

    /// False once the connection is lost.
    private func send(
        _ isSeen: Bool, _ marks: MailSeenMarks, using client: any MailClient, for signIn: SignIn
    ) async throws -> Bool {
        let all = marks.uids(marked: isSeen)
        for start in stride(from: 0, to: all.count, by: MailConstants.seenMarksPerCommand) where signIn.isCurrent {
            let now = waiting(in: marks.folder, uidValidity: marks.uidValidity).seen
            let uids = all[start..<min(start + MailConstants.seenMarksPerCommand, all.count)].filter { now[$0] == isSeen }
            guard !uids.isEmpty else { continue }
            let refused: [MailboxEvents.Event]
            do {
                try await client.setFlag(.seen, on: isSeen, folder: marks.folder, uids: uids, expectedUIDValidity: marks.uidValidity)
                refused = []
            } catch where Self.endsTheRequest(error) {
                throw error
            } catch MailClientError.serverBusy {
                return true
            } catch where MailErrorClass(error)?.closesConnection == true {
                return false
            } catch MailClientError.folderChanged {
                refused = [.folderChanged(marks.folder)]
            } catch {
                AppLogger.mail.error("Read marks refused: \(String(describing: error), privacy: .private)")
                guard let state = try await stateOfRefused(uids, wanted: isSeen, in: marks, client: client) else { return false }
                refused = state
            }
            forgetUnlessChanged(uids, marked: isSeen, in: marks, for: signIn)
            if !refused.isEmpty, signIn.isCurrent { await announce(refused, in: marks) }
        }
        return true
    }

    /// A mail marked again since keeps what its newer mark shows.
    @MainActor
    private func announce(_ refused: [MailboxEvents.Event], in marks: MailSeenMarks) {
        let newer = waiting(in: marks.folder, uidValidity: marks.uidValidity).seen
        onRefused?(refused.filter { event in
            guard case let .seenRefused(_, uid, _) = event else { return true }
            return newer[uid] == nil
        })
    }

    /// Nil when the connection answers nothing, which says nothing about the marks.
    private func stateOfRefused(
        _ uids: [UInt32], wanted isSeen: Bool, in marks: MailSeenMarks, client: any MailClient
    ) async throws -> [MailboxEvents.Event]? {
        var read: [MailSummary] = []
        do {
            do {
                read = try await client.summaries(folder: marks.folder, uids: uids, expectedUIDValidity: marks.uidValidity)
            } catch where !Self.endsTheRequest(error) {
                _ = try await client.status(folder: MailConstants.inbox)
            }
        } catch where !Self.endsTheRequest(error) {
            return nil
        }
        let seen = Dictionary(read.map { ($0.uid, $0.isSeen) }) { $1 }
        return uids.map { .seenRefused(folder: marks.folder, uid: $0, isSeen: seen[$0] ?? !isSeen) }
    }

    private static func endsTheRequest(_ error: any Error) -> Bool {
        Task.isCancelled || error as? MailClientError == .authenticationFailed
    }

    private func forgetUnlessChanged(_ uids: [UInt32], marked isSeen: Bool, in marks: MailSeenMarks, for signIn: SignIn) {
        change(marks.folder, marks.uidValidity, for: signIn) { seen in
            for uid in uids where seen[uid] == isSeen { seen[uid] = nil }
        }
    }

    private func change(_ folder: String, _ uidValidity: UInt32, for signIn: SignIn, _ edit: (inout [UInt32: Bool]) -> Void) {
        Self.writing.withLock {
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
