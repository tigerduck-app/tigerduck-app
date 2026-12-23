#if os(iOS)
import Foundation
@testable import TigerDuck

final class InMemoryMailPreferences: MailPreferenceFields, @unchecked Sendable {
    private let lock = NSLock()

    private var _studentID: String?
    private var _displayName: String?
    private var _notificationsEnabled = true
    private var _inboxUIDValidity: UInt32?
    private var _inboxNextUID: UInt32?
    private var _authFailed = false
    private var _demoActive = false
    private var _lastCheckAt: Date?
    private var _cacheWipePending = false
    private var _muteSettings = MailMuteSettings()
    private var _inboxMutedUIDs: MailMutedUIDs?
    private var _seenMarks: [MailSeenMarks] = []
    var beforeSeenMarksChange: (() -> Void)?
    private var ownedByFolder: [String: OwnedDeleted] = [:]

    var studentID: String? {
        get { lock.withLock { _studentID } }
        set { lock.withLock { _studentID = newValue } }
    }
    var displayName: String? {
        get { lock.withLock { _displayName } }
        set { lock.withLock { _displayName = newValue } }
    }
    var notificationsEnabled: Bool {
        get { lock.withLock { _notificationsEnabled } }
        set { lock.withLock { _notificationsEnabled = newValue } }
    }
    var inboxUIDValidity: UInt32? {
        get { lock.withLock { _inboxUIDValidity } }
        set { lock.withLock { _inboxUIDValidity = newValue } }
    }
    var inboxNextUID: UInt32? {
        get { lock.withLock { _inboxNextUID } }
        set { lock.withLock { _inboxNextUID = newValue } }
    }
    var authFailed: Bool {
        get { lock.withLock { _authFailed } }
        set { lock.withLock { _authFailed = newValue } }
    }
    var demoActive: Bool {
        get { lock.withLock { _demoActive } }
        set { lock.withLock { _demoActive = newValue } }
    }
    var cacheWipePending: Bool {
        get { lock.withLock { _cacheWipePending } }
        set { lock.withLock { _cacheWipePending = newValue } }
    }
    var lastCheckAt: Date? {
        get { lock.withLock { _lastCheckAt } }
        set { lock.withLock { _lastCheckAt = newValue } }
    }
    var muteSettings: MailMuteSettings {
        get { lock.withLock { _muteSettings } }
        set { lock.withLock { _muteSettings = newValue } }
    }
    var inboxMutedUIDs: MailMutedUIDs? {
        get { lock.withLock { _inboxMutedUIDs } }
        set { lock.withLock { _inboxMutedUIDs = newValue } }
    }
    var seenMarks: [MailSeenMarks] {
        get { lock.withLock { _seenMarks } }
        set {
            beforeSeenMarksChange?()
            lock.withLock { _seenMarks = newValue }
        }
    }

    func ownedDeleted(folder: String, uidValidity: UInt32) -> OwnedDeleted {
        lock.withLock {
            guard let stored = ownedByFolder[folder], stored.uidValidity == uidValidity else {
                return OwnedDeleted(folder: folder, uidValidity: uidValidity, uids: [])
            }
            return stored
        }
    }

    func setOwnedDeleted(_ owned: OwnedDeleted) {
        lock.withLock {
            if owned.uids.isEmpty {
                ownedByFolder[owned.folder] = nil
            } else {
                ownedByFolder[owned.folder] = owned
            }
        }
    }

    func reset() {
        lock.withLock {
            _studentID = nil
            _displayName = nil
            _notificationsEnabled = true
            _inboxUIDValidity = nil
            _inboxNextUID = nil
            _authFailed = false
            _demoActive = false
            _lastCheckAt = nil
            _muteSettings = MailMuteSettings()
            _inboxMutedUIDs = nil
            _seenMarks = []
            ownedByFolder = [:]
        }
    }
}

final class InMemoryMailSecretStorage: MailSecretStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String] = [:]

    func save(_ value: String, forKey key: String) throws { lock.withLock { values[key] = value } }
    func load(forKey key: String) -> String? { lock.withLock { values[key] } }
    func delete(forKey key: String) { lock.withLock { values[key] = nil } }
    func deleteAll() { lock.withLock { values = [:] } }
}

extension MailCache {
    func savePage(_ page: MailFolderPage) {
        savePage(page, unlessWipedSince: wipeCount)
    }

    func saveDetail(_ detail: MailMessageDetail, folder: String, uidValidity: UInt32) {
        saveDetail(detail, folder: folder, uidValidity: uidValidity, unlessWipedSince: wipeCount)
    }

    func saveSource(_ source: String, folder: String, uidValidity: UInt32, uid: UInt32) {
        saveSource(source, folder: folder, uidValidity: uidValidity, uid: uid, unlessWipedSince: wipeCount)
    }
}

enum SchoolMailTestDoubles {
    static func temporaryCache(bodyLimitBytes: Int = MailConstants.bodyCacheLimitBytes) -> MailCache {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SchoolMailTests-\(UUID().uuidString)", isDirectory: true)
        return MailCache(directory: directory, bodyLimitBytes: bodyLimitBytes)
    }

    static func summary(uid: UInt32, seen: Bool = false) -> MailSummary {
        MailSummary(uid: uid, fromName: "教務處", fromAddress: "office@mail.ntust.edu.tw", to: nil, cc: nil,
                    subject: "公告 \(uid)", date: Date(timeIntervalSince1970: 1_789_000_000), isSeen: seen,
                    isAnswered: false, isDeleted: false, size: 10, hasAttachments: false, isExternal: false)
    }
}
#endif
