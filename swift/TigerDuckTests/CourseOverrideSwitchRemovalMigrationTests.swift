import Defaults
import Foundation
import Testing
@testable import TigerDuck

private let doneKey = "CourseOverrideSwitchRemovalMigration.v1.done"

@MainActor
struct CourseOverrideSwitchRemovalMigrationTests {
    private static func withUpdatedInstall(courses: Bool = true, colors: Bool?, names: Bool?, _ body: () -> Void) async {
        await withExclusiveRealDefaults {
            let saved = (
                Defaults[.categoriesSyncedOnce], Defaults[.pendingConflictCategories],
                Defaults[.syncCourses], Defaults[.syncPreferencesPushPending]
            )
            let keys = [doneKey, "syncCourseColors", "syncCourseNames"]
            let savedKeys = keys.map { UserDefaults.standard.object(forKey: $0) }
            defer {
                Defaults[.categoriesSyncedOnce, for: testSignIn] = saved.0
                Defaults[.pendingConflictCategories, for: testSignIn] = saved.1
                Defaults[.syncCourses] = saved.2
                Defaults[.syncPreferencesPushPending] = saved.3
                for (key, value) in zip(keys, savedKeys) { UserDefaults.standard.set(value, forKey: key) }
            }
            Defaults[.categoriesSyncedOnce, for: testSignIn] = Set(SyncCategory.allCases)
            Defaults[.pendingConflictCategories, for: testSignIn] = []
            Defaults[.syncCourses] = courses
            Defaults[.syncPreferencesPushPending] = false
            for (key, value) in zip(keys, [nil, colors, names]) { UserDefaults.standard.set(value, forKey: key) }
            body()
        }
    }

    @Test("a switch that was off at the update has its category checked before it syncs, and the backend hears it is on", arguments: [
        (false, true, [SyncCategory.courseColors]), (true, false, [.courseNames]), (false, false, [.courseColors, .courseNames]),
    ] as [(Bool, Bool, Set<SyncCategory>)])
    func aSwitchedOffCategoryIsChecked(colors: Bool, names: Bool, checked: Set<SyncCategory>) async {
        await Self.withUpdatedInstall(colors: colors, names: names) {
            CourseOverrideSwitchRemovalMigration.runIfNeeded(signedIn: true)

            #expect(Defaults[.pendingConflictCategories] == checked)
            #expect(Defaults[.syncPreferencesPushPending])

            Defaults[.pendingConflictCategories, for: testSignIn] = []
            CourseOverrideSwitchRemovalMigration.runIfNeeded(signedIn: true)
            #expect(Defaults[.pendingConflictCategories].isEmpty)
        }
    }

    @Test("switches that were on or never touched check nothing, nor does one off under a class table that is off", arguments: [
        (true, nil, nil), (true, true, true), (false, false, false),
    ] as [(Bool, Bool?, Bool?)])
    func nothingElseIsChecked(courses: Bool, colors: Bool?, names: Bool?) async {
        await Self.withUpdatedInstall(courses: courses, colors: colors, names: names) {
            CourseOverrideSwitchRemovalMigration.runIfNeeded(signedIn: true)

            #expect(Defaults[.pendingConflictCategories].isEmpty)
        }
    }
}
