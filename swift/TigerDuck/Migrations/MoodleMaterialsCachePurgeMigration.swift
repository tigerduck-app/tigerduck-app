import Foundation

/// A Materials list in `materials.json` may hold label and summary text whose credential check ran
/// without the private access key. The feed reads `materials-v2.json`, so this only frees the old
/// files.
enum MoodleMaterialsCachePurgeMigration {
    private static let doneKey = "MoodleMaterialsCachePurgeMigration.v1.done"

    static func runIfNeeded(root: URL = MoodleFiles.shared.moodleDir) {
        guard !AppUserDefaults.standard.bool(forKey: doneKey) else { return }
        var failed = false
        func attempt(_ work: () throws -> Void) {
            do {
                try work()
            } catch {
                let code = (error as? CocoaError)?.code
                if code != .fileNoSuchFile, code != .fileReadNoSuchFile { failed = true }
            }
        }
        var accounts: [URL] = []
        attempt { accounts = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) }
        for account in accounts {
            var courses: [URL] = []
            attempt {
                courses = try FileManager.default.contentsOfDirectory(
                    at: account.appendingPathComponent("courses", isDirectory: true), includingPropertiesForKeys: nil
                )
            }
            for course in courses {
                attempt { try FileManager.default.removeItem(at: course.appendingPathComponent("materials.json")) }
            }
        }
        if failed {
            AppLogger.breadcrumb("moodle materials cache purge failed, retrying next launch", category: "moodle")
        } else {
            AppUserDefaults.standard.set(true, forKey: doneKey)
        }
    }
}
