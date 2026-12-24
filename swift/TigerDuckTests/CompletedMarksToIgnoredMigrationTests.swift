import Foundation
import Testing
import UIKit
@testable import TigerDuck

private let doneKey = "CompletedMarksToIgnoredMigration.v1.done"

@MainActor
@Suite(.serialized)
struct CompletedMarksToIgnoredMigrationTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CompletedMarksToIgnoredMigrationTests-\(UUID().uuidString)", isDirectory: true)
    private let folders: CacheFolders
    private let store: AssignmentStore
    private var completedURL: URL { folders.persistentFiles.url(CompletedMarksToIgnoredMigration.completedFile) }

    init() {
        folders = CacheFolders(
            cache: root.appendingPathComponent("cache", isDirectory: true),
            persistent: root.appendingPathComponent("persistent", isDirectory: true)
        )
        store = AssignmentStore(folders: folders)
        UserDefaults.standard.removeObject(forKey: doneKey)
    }

    private func cleanUp() {
        try? FileManager.default.removeItem(at: root)
        UserDefaults.standard.removeObject(forKey: doneKey)
    }

    private func setMode(_ mode: Int, of filename: String) throws {
        try FileManager.default.setAttributes(
            [.posixPermissions: mode], ofItemAtPath: folders.persistentFiles.url(filename).path
        )
    }

    @Test("Assignments marked complete join the ignored ones, once")
    func completedMarksBecomeIgnored() {
        defer { cleanUp() }
        store.replaceArchivedAssignmentIds(["1"], for: testSignIn)
        folders.persistentFiles.save(["1", "2"], to: CompletedMarksToIgnoredMigration.completedFile)

        CompletedMarksToIgnoredMigration.runIfNeeded(folders: folders, store: store, center: NotificationCenter())
        #expect(store.loadArchivedAssignmentIds() == ["1", "2"])
        #expect(!FileManager.default.fileExists(atPath: completedURL.path))

        store.replaceArchivedAssignmentIds([], for: testSignIn)
        CompletedMarksToIgnoredMigration.runIfNeeded(folders: folders, store: store, center: NotificationCenter())
        #expect(store.loadArchivedAssignmentIds().isEmpty)
    }

    @Test("A write that fails keeps the completed marks for a later launch")
    func aFailedWriteKeepsTheMarks() throws {
        defer { cleanUp() }
        store.replaceArchivedAssignmentIds(["1"], for: testSignIn)
        folders.persistentFiles.save(["2"], to: CompletedMarksToIgnoredMigration.completedFile)
        let folder = folders.persistent.path
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)

        CompletedMarksToIgnoredMigration.runIfNeeded(folders: folders, store: store, center: NotificationCenter())
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder)
        #expect(store.loadArchivedAssignmentIds() == ["1"])
        #expect(FileManager.default.fileExists(atPath: completedURL.path))

        CompletedMarksToIgnoredMigration.runIfNeeded(folders: folders, store: store, center: NotificationCenter())
        #expect(store.loadArchivedAssignmentIds() == ["1", "2"])
    }

    @Test("A phone with no completed marks keeps its ignored ones")
    func nothingToMove() {
        defer { cleanUp() }
        store.replaceArchivedAssignmentIds(["1"], for: testSignIn)
        CompletedMarksToIgnoredMigration.runIfNeeded(folders: folders, store: store, center: NotificationCenter())
        #expect(store.loadArchivedAssignmentIds() == ["1"])
    }

    @Test(
        "While a locked phone keeps either file closed nothing is written, and unlocking moves the marks",
        arguments: [CompletedMarksToIgnoredMigration.completedFile, "archived_assignments.json"]
    )
    func aLockedPhoneWaitsForTheUnlock(closedFile: String) throws {
        defer { cleanUp() }
        store.replaceArchivedAssignmentIds(["1"], for: testSignIn)
        folders.persistentFiles.save(["2"], to: CompletedMarksToIgnoredMigration.completedFile)
        // Mode 000 stands in for the lock screen: the file is there and does not open.
        try setMode(0o000, of: closedFile)
        let center = NotificationCenter()

        CompletedMarksToIgnoredMigration.runIfNeeded(folders: folders, store: store, center: center)
        try setMode(0o644, of: closedFile)
        #expect(store.loadArchivedAssignmentIds() == ["1"])
        #expect(FileManager.default.fileExists(atPath: completedURL.path))

        center.post(name: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil)
        #expect(store.loadArchivedAssignmentIds() == ["1", "2"])
    }
}
