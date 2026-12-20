import Foundation

/// A stored Materials list may hold label and summary text whose credential check ran without the
/// private access key. Each course's list goes, and the next open fetches it again.
enum MoodleMaterialsCachePurgeMigration {
    private static let doneKey = "MoodleMaterialsCachePurgeMigration.v1.done"

    static func runIfNeeded(root: URL = MoodleFiles.shared.moodleDir) {
        guard !AppUserDefaults.standard.bool(forKey: doneKey) else { return }
        let accounts = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for account in accounts {
            let courses = account.appendingPathComponent("courses", isDirectory: true)
            let ids = (try? FileManager.default.contentsOfDirectory(at: courses, includingPropertiesForKeys: nil)) ?? []
            for course in ids {
                try? FileManager.default.removeItem(at: course.appendingPathComponent("materials.json"))
            }
        }
        AppUserDefaults.standard.set(true, forKey: doneKey)
    }
}
