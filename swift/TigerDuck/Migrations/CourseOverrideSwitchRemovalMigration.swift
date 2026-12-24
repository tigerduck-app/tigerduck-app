import Defaults
import Foundation

enum CourseOverrideSwitchRemovalMigration {
    private static let doneKey = "CourseOverrideSwitchRemovalMigration.v1.done"
    private static let removed: [(key: String, category: SyncCategory)] = [
        ("syncCourseColors", .courseColors), ("syncCourseNames", .courseNames),
    ]

    static func runIfNeeded(signedIn: Bool) {
        let defaults = AppUserDefaults.standard
        guard !defaults.bool(forKey: doneKey) else { return }
        defer { defaults.set(true, forKey: doneKey) }
        for (key, category) in removed where defaults.object(forKey: key) as? Bool == false {
            Defaults[.syncPreferencesPushPending] = true
            guard Defaults[.syncCourses] else { continue }
            SyncConflicts.markForReenableCheck(category, signedIn: signedIn, for: AccountSession.school.currentSignIn)
        }
        removed.forEach { defaults.removeObject(forKey: $0.key) }
    }
}
