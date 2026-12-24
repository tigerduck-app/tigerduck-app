import Foundation

enum CompletedMarksToIgnoredMigration {
    static let completedFile = "locally_completed_assignments.json"

    private static let doneKey = "CompletedMarksToIgnoredMigration.v1.done"

    static func runIfNeeded(
        folders: CacheFolders = .app, store: AssignmentStore = .shared, center: NotificationCenter = .default
    ) {
        guard !AppUserDefaults.standard.bool(forKey: doneKey) else { return }
        let files = folders.persistentFiles
        guard let completed: [String] = files.loadIfReadable(completedFile, empty: []),
              let ignored: [String] = files.loadIfReadable("archived_assignments.json", empty: []) else {
            return ProtectedDataRetry.once(center: center) { runIfNeeded(folders: folders, store: store, center: center) }
        }
        if !completed.isEmpty {
            store.replaceArchivedAssignmentIds(Set(ignored + completed), for: AccountSession.school.currentSignIn)
            guard store.loadArchivedAssignmentIds().isSuperset(of: completed) else { return }
        }
        files.remove(completedFile)
        AppUserDefaults.standard.set(true, forKey: doneKey)
    }
}
