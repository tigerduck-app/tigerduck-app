import Foundation
import Testing
@testable import TigerDuck

private let doneKey = "MoodleUncheckedCopiesPurgeMigration.v1.done"

@Suite(.serialized)
@MainActor
final class MoodleUncheckedCopiesPurgeMigrationTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    private var records: URL { root.appendingPathComponent("records", isDirectory: true) }
    private var downloads: URL { root.appendingPathComponent("downloads", isDirectory: true) }

    init() {
        UserDefaults.standard.removeObject(forKey: doneKey)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
        UserDefaults.standard.removeObject(forKey: doneKey)
    }

    private func write(_ path: String) throws -> URL {
        let file = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: file)
        return file
    }

    private func exists(_ file: URL) -> Bool {
        FileManager.default.fileExists(atPath: file.path)
    }

    private func migrate() {
        MoodleUncheckedCopiesPurgeMigration.runIfNeeded(records: records, downloads: downloads)
    }

    @Test("every account's unchecked lists and the files downloaded with them go once; the rest stays")
    func purgesOnce() throws {
        let unchecked = try [
            write("records/B11000000/courses/20119/materials.json"),
            write("records/B11000001/courses/20119/materials-v2.json"),
            write("downloads/B11000000/20119/m9301/0123456789abcdef/k3y slides.pdf"),
            write("downloads/B11000001/20120/p7001/0123456789abcdef/MoodleDownload-half"),
        ]
        let kept = try [
            write("records/B11000000/courses/20119/materials-v3.json"),
            write("records/B11000000/courses/20119/grades.json"),
            write("downloads/B11000000/pictures/42.jpg"),
            write("downloads/B11000000/files/20119/m9301/0123456789abcdef/slides.pdf"),
        ]

        migrate()

        #expect(unchecked.filter(exists).isEmpty)
        #expect(kept.allSatisfy(exists))
        let later = try write("records/B11000000/courses/20119/materials-v2.json")
        migrate()
        #expect(exists(later))
    }

    @Test("a copy that cannot be removed leaves the purge to the next launch", arguments: [
        ("records/B11000000/courses/20119", "materials-v2.json"),
        ("downloads/B11000000/20119", "slides.pdf"),
    ])
    func retriesAfterAFailure(folder: String, name: String) throws {
        let file = try write("\(folder)/\(name)")
        let locked = root.appendingPathComponent(folder)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)

        migrate()
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
        #expect(exists(file))
        #expect(!UserDefaults.standard.bool(forKey: doneKey))

        migrate()
        #expect(!exists(file))
        #expect(UserDefaults.standard.bool(forKey: doneKey))
    }

    @Test("a folder that cannot be looked into leaves the purge to the next launch")
    func retriesAfterAnUnreadableFolder() throws {
        let list = try write("records/B11000000/courses/20119/materials-v2.json")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: root.path)

        migrate()
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path)
        #expect(exists(list))
        #expect(!UserDefaults.standard.bool(forKey: doneKey))
    }

    @Test("a loose file beside the folders does not hold the purge back")
    func looseFiles() throws {
        let loose = try [write("records/.DS_Store"), write("downloads/.DS_Store"), write("downloads/B11000000/.DS_Store")]
        let list = try write("records/B11000000/courses/20119/materials-v2.json")

        migrate()

        #expect(!exists(list) && loose.allSatisfy(exists))
        #expect(UserDefaults.standard.bool(forKey: doneKey))
    }

    @Test("a device with neither folder is done at once")
    func nothingStored() {
        migrate()
        #expect(UserDefaults.standard.bool(forKey: doneKey))
    }

    @Test("the Materials page reads and downloads where no purged copy was")
    func newPlaces() {
        #expect(MoodleCourseMaterials.cacheName(courseId: 7) == "courses/7/materials-v3")
        let file = MoodleFile(name: "a.pdf", size: 1, url: "", mimeType: nil, modified: nil)
        let location = MoodleFileDownloads(root: downloads).location(of: file, owner: .module(1), courseId: 7, account: "B11000000")
        #expect(location.path.hasPrefix(downloads.appendingPathComponent("B11000000/files/7/m1").path))
    }
}
