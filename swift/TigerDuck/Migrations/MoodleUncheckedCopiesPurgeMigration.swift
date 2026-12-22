import Foundation

/// Materials lists stored as `materials.json` or `materials-v2.json`, and the names of course files
/// downloaded with them, may hold a private access key they were never checked for. Nothing reads
/// either any more, so this only frees them. Member pictures stay.
enum MoodleUncheckedCopiesPurgeMigration {
    private static let doneKey = "MoodleUncheckedCopiesPurgeMigration.v1.done"
    private static let listNames: Set<String> = ["materials.json", "materials-v2.json"]

    static func runIfNeeded(
        records: URL = MoodleFiles.shared.moodleDir, downloads: URL = MoodleFiles.shared.moodleFilesDir
    ) {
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
        func entries(of folder: URL) -> [URL] {
            guard (try? folder.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { return [] }
            var found: [URL] = []
            attempt { found = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) }
            return found
        }
        let courses = entries(of: records).flatMap { entries(of: $0.appendingPathComponent("courses", isDirectory: true)) }
        for list in courses.flatMap({ course in listNames.map { course.appendingPathComponent($0) } }) {
            attempt { try FileManager.default.removeItem(at: list) }
        }
        for course in entries(of: downloads).flatMap(entries) where Int(course.lastPathComponent) != nil {
            attempt { try FileManager.default.removeItem(at: course) }
        }
        if failed {
            AppLogger.breadcrumb("moodle unchecked copies purge failed, retrying next launch", category: "moodle")
        } else {
            AppUserDefaults.standard.set(true, forKey: doneKey)
        }
    }
}
