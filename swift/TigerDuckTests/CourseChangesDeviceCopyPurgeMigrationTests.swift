import Foundation
import Testing
@testable import TigerDuck

@Suite(.serialized)
struct CourseChangesDeviceCopyPurgeMigrationTests {
    private static let doneKey = "CourseChangesDeviceCopyPurgeMigration.v1.done"

    @Test("the device-wide feed and its tag an older build stored are deleted once")
    func deletesTheOldKeysOnce() async {
        await withExclusiveRealDefaults {
            let defaults = AppUserDefaults.standard
            let saved = defaults.object(forKey: Self.doneKey)
            defer {
                CourseChangesDeviceCopyPurgeMigration.legacyKeys.forEach(defaults.removeObject(forKey:))
                defaults.set(saved, forKey: Self.doneKey)
            }
            defaults.removeObject(forKey: Self.doneKey)
            CourseChangesDeviceCopyPurgeMigration.legacyKeys.forEach { defaults.set(Data("old".utf8), forKey: $0) }

            CourseChangesDeviceCopyPurgeMigration.runIfNeeded()

            #expect(CourseChangesDeviceCopyPurgeMigration.legacyKeys.allSatisfy { defaults.object(forKey: $0) == nil })
            CourseChangesDeviceCopyPurgeMigration.legacyKeys.forEach { defaults.set(Data("new".utf8), forKey: $0) }
            CourseChangesDeviceCopyPurgeMigration.runIfNeeded()
            #expect(CourseChangesDeviceCopyPurgeMigration.legacyKeys.allSatisfy { defaults.object(forKey: $0) != nil })
        }
    }
}
