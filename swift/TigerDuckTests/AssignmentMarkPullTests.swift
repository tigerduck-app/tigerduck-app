import Testing
@testable import TigerDuck

struct MergedMarksTests {
    @Test("Marks follow the server unless an edit of them has not reached it")
    func unprotectedMarksFollowTheServer() {
        let merged = AssignmentMarksReconciler.mergedMarks(server: ["1", "2"], local: ["2", "3"], protected: [])
        #expect(merged == ["1", "2"])
    }

    @Test("An edit not on the server yet keeps the local status, set or cleared")
    func protectedMarksKeepTheLocalStatus() {
        let merged = AssignmentMarksReconciler.mergedMarks(server: ["1", "2"], local: ["3"], protected: ["2", "3"])
        #expect(merged == ["1", "3"])
    }
}

struct ServerIgnoredAssignmentsTests {
    @Test("Ignored, archived and an older app's completed marks all read as ignored, by either id")
    func everyMarkReadsAsIgnored() {
        let json: [String: Any] = [
            "assignments": [["id": 90, "moodle_assignment_id": 5]],
            "assignment_overrides": [
                ["moodle_assignment_id": 1, "local_status": "ignored"],
                ["moodle_assignment_id": 2, "local_status": "archived"],
                ["moodle_assignment_id": 3, "local_status": "locally_completed"],
                ["moodle_assignment_id": 4, "local_status": "none"],
                ["user_assignment_id": 90, "local_status": "locally_completed"],
                ["user_assignment_id": 91, "local_status": "ignored"],
            ] as [[String: Any]],
        ]
        #expect(AssignmentMarksReconciler.ignoredIds(in: json) == ["1", "2", "3", "5"])
        #expect(AssignmentMarksReconciler.ignoredIds(in: [:]).isEmpty)
    }
}

struct KeepLocalMarkTests {
    @Test("Keep Local clears the marks only the server has and leaves this device's")
    func keepLocalClearsServerOnlyMarks() {
        let cleared = AssignmentMarksReconciler.assignmentMarksToClear(server: ["1", "2", "3"], local: ["2", "4"])

        #expect(cleared == ["1", "3"])
    }
}

struct FirstSyncMarkUploadTests {
    @Test("The account's first sync uploads local marks the server lacks")
    func firstSyncUploadsLocalMarks() {
        #expect(FullSyncRunner.uploadsLocalMarksAsFirstSync(syncedBefore: false, serverHasMarks: false, localHasMarks: true))
    }

    @Test("After the first sync an empty server is the truth")
    func laterSyncsTakeTheEmptyServer() {
        #expect(!FullSyncRunner.uploadsLocalMarksAsFirstSync(syncedBefore: true, serverHasMarks: false, localHasMarks: true))
    }

    @Test("Marks on the server are applied, never overwritten by a first sync")
    func serverMarksAreApplied() {
        #expect(!FullSyncRunner.uploadsLocalMarksAsFirstSync(syncedBefore: false, serverHasMarks: true, localHasMarks: true))
    }
}

struct MarkPullGateTests {
    @Test("With the Assignments switch off, the server's marks are never applied",
          arguments: [false, true], [false, true])
    func switchOffLeavesMarks(conflictCheckPending: Bool, editedDuringFetch: Bool) {
        let reason = SyncPolicy.reasonToLeaveMarks(
            syncsMarks: false, conflictCheckPending: conflictCheckPending,
            uploadedLocalMarks: false, editedDuringFetch: editedDuringFetch
        )
        #expect(reason == .switchedOff)
    }

    @Test("With the switch on and nothing in the way, the server's marks are applied")
    func switchOnAppliesMarks() {
        #expect(SyncPolicy.reasonToLeaveMarks(
            syncsMarks: true, conflictCheckPending: false, uploadedLocalMarks: false, editedDuringFetch: false
        ) == nil)
    }
}
