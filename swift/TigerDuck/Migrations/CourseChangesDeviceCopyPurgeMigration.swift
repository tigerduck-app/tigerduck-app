import Foundation

enum CourseChangesDeviceCopyPurgeMigration {
    static let legacyKeys = ["courseChangesCache", "courseChangesETag"]

    private static let doneKey = "CourseChangesDeviceCopyPurgeMigration.v1.done"

    static func runIfNeeded() {
        guard !AppUserDefaults.standard.bool(forKey: doneKey) else { return }
        legacyKeys.forEach(AppUserDefaults.standard.removeObject(forKey:))
        AppUserDefaults.standard.set(true, forKey: doneKey)
    }
}
