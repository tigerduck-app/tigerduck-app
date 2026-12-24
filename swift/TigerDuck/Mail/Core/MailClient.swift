#if os(iOS)
import Foundation

nonisolated enum MailClientError: Error, Equatable, Sendable {
    case authenticationFailed
    case certificateRejected
    case unreachable
    /// The password went out and was neither accepted nor refused, so NTUST may have counted a
    /// failed login.
    case signInUnanswered
    case serverBusy
    case searchUnsupported
    case folderChanged
    case sendUnconfirmed
    case protocolError(String)
}

/// A result whose work caught a rejected password, or a sign-in left unanswered, instead of
/// throwing it.
nonisolated protocol MailCaughtRejection {
    var rejectedPassword: Bool { get }
    var lostSignIn: Bool { get }
}

extension MailCaughtRejection {
    nonisolated var lostSignIn: Bool { false }
}

nonisolated enum MailFlag: String, Codable, Sendable {
    case seen, answered, flagged, deleted, draft
}

protocol MailClient: Actor {
    func login(studentID: String, password: String, unless isCancelled: @escaping @MainActor () -> Bool) async throws
    func logout() async
    func listFolders() async throws -> [String]
    func status(folder: String) async throws -> MailboxStatusInfo
    func page(folder: String, olderThanSequence: Int?, pageSize: Int) async throws -> MailFolderPage
    /// Summaries with UID ≥ `fromUID`. Implementations may return one extra message below
    /// `fromUID` (the IMAP `n:*` quirk); callers filter.
    func summaries(folder: String, fromUID: UInt32) async throws -> [MailSummary]
    func summaries(folder: String, uids: [UInt32], expectedUIDValidity: UInt32?) async throws -> [MailSummary]
    func flags(folder: String, uids: ClosedRange<UInt32>, expectedUIDValidity: UInt32?) async throws -> [UInt32: MailFlags]
    func detail(folder: String, uid: UInt32, expectedUIDValidity: UInt32?, inlineImages: Bool) async throws -> MailMessageDetail
    func rawSource(folder: String, uid: UInt32, expectedUIDValidity: UInt32?) async throws -> Data
    func attachment(folder: String, uid: UInt32, part: MailBodyPart, expectedUIDValidity: UInt32?) async throws -> Data
    func undeletedUIDs(folder: String) async throws -> (uids: [UInt32], uidValidity: UInt32)
    func searchTexts(folder: String, uids: [UInt32], expectedUIDValidity: UInt32) async throws -> [UInt32: MailSearchText]
    func setFlag(_ flag: MailFlag, on: Bool, folder: String, uids: [UInt32], expectedUIDValidity: UInt32?) async throws
    func storesFlagged(folder: String) async throws -> Bool
    func copy(folder: String, uids: [UInt32], to target: String, expectedUIDValidity: UInt32) async throws
    func deletedUIDs(folder: String, expectedUIDValidity: UInt32) async throws -> Set<UInt32>
    func expunge(folder: String, expectedUIDValidity: UInt32) async throws
    func createFolder(_ name: String) async throws
    func append(_ message: Data, to folder: String, flags: [MailFlag]) async throws
    func containsMessageID(_ messageID: String, in folder: String) async throws -> Bool
    func send(
        _ message: Data, from sender: String, to recipients: [String], unless isCancelled: @escaping @MainActor () -> Bool
    ) async throws
}

extension MailClient {
    func login(studentID: String, password: String) async throws {
        try await login(studentID: studentID, password: password, unless: { false })
    }

    func detail(folder: String, uid: UInt32, expectedUIDValidity: UInt32?) async throws -> MailMessageDetail {
        try await detail(folder: folder, uid: uid, expectedUIDValidity: expectedUIDValidity, inlineImages: true)
    }
}
#endif
