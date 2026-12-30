import Foundation

struct InboxFiles: AccountScoped {
    var folders: CacheFolders = .app

    static func forgetAccount(in storage: AccountStorage) {
        storage.folders.persistentFiles.remove("inbox.json")
    }

    /// Nil until the first unlock after a restart, which opens the file.
    func load() -> InboxDocument? {
        folders.persistentFiles.loadIfReadable("inbox.json", empty: InboxDocument())
    }

    func save(_ document: InboxDocument) {
        folders.persistentFiles.save(document, to: "inbox.json", readableWhileLocked: true)
    }
}
