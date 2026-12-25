import Foundation

struct WithdrawnCourseFiles: AccountScoped {
    var folders: CacheFolders = .app

    static func forgetAccount(in storage: AccountStorage) {
        storage.folders.persistentFiles.remove("withdrawn_courses.json")
    }

    func load(semester: String) -> [SDCourse] {
        (stored()[semester] ?? []).map {
            let course = $0.toSDCourse()
            course.isWithdrawn = true
            return course
        }
    }

    func save(_ courses: [SDCourse], semester: String) {
        var stored = stored()
        stored[semester] = courses.isEmpty ? nil : courses.map { CachedCourse(from: $0) }
        folders.persistentFiles.save(stored, to: "withdrawn_courses.json")
    }

    private func stored() -> [String: [CachedCourse]] {
        folders.persistentFiles.load("withdrawn_courses.json") ?? [:]
    }
}
