import Foundation
import Testing
@testable import TigerDuck

private let doneKey = "MoodleMaterialsCachePurgeMigration.v1.done"

@Suite(.serialized)
struct MoodleMaterialsCachePurgeMigrationTests {
    init() {
        UserDefaults.standard.removeObject(forKey: doneKey)
    }

    @Test("every account's cached Materials lists go once, and the other course caches stay")
    func purgesMaterialsOnce() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: root)
            UserDefaults.standard.removeObject(forKey: doneKey)
        }
        let course = root.appendingPathComponent("B11000000/courses/20119", isDirectory: true)
        try FileManager.default.createDirectory(at: course, withIntermediateDirectories: true)
        for name in ["materials.json", "grades.json"] {
            try Data("{}".utf8).write(to: course.appendingPathComponent(name))
        }

        MoodleMaterialsCachePurgeMigration.runIfNeeded(root: root)

        #expect(!FileManager.default.fileExists(atPath: course.appendingPathComponent("materials.json").path))
        #expect(FileManager.default.fileExists(atPath: course.appendingPathComponent("grades.json").path))

        try Data("{}".utf8).write(to: course.appendingPathComponent("materials.json"))
        MoodleMaterialsCachePurgeMigration.runIfNeeded(root: root)
        #expect(FileManager.default.fileExists(atPath: course.appendingPathComponent("materials.json").path))
    }

    @Test("a list that cannot be removed leaves the purge to the next launch")
    func retriesAfterAFailure() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let course = root.appendingPathComponent("B11000000/courses/20119", isDirectory: true)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: course.path)
            try? FileManager.default.removeItem(at: root)
            UserDefaults.standard.removeObject(forKey: doneKey)
        }
        try FileManager.default.createDirectory(at: course, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: course.appendingPathComponent("materials.json"))
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: course.path)

        MoodleMaterialsCachePurgeMigration.runIfNeeded(root: root)
        #expect(!UserDefaults.standard.bool(forKey: doneKey))

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: course.path)
        MoodleMaterialsCachePurgeMigration.runIfNeeded(root: root)
        #expect(UserDefaults.standard.bool(forKey: doneKey))
        #expect(!FileManager.default.fileExists(atPath: course.appendingPathComponent("materials.json").path))
    }

    @Test("the Materials feed reads a file the purged name never was")
    func feedNameDiffers() {
        #expect(MoodleCourseMaterials.cacheName(courseId: 7) == "courses/7/materials-v2")
    }
}
