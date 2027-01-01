import Defaults
import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct UndatedAssignmentTests {
    private static let now = Date(timeIntervalSince1970: 1_790_600_000)
    private static let hour: TimeInterval = 3_600

    private static func assignment(
        _ id: String, due offset: TimeInterval?, published: TimeInterval? = nil
    ) -> SDAssignment {
        SDAssignment(
            assignmentId: id, courseNo: "CS3105301", courseName: "Data Structures", title: "HW \(id)",
            dueDate: offset.map { now + $0 }, publishedAt: published.map { now + $0 }
        )
    }

    @Test("every list keeps the dated in today's order and puts the undated after them, by title")
    func undatedFollowTheDatedByTitle() {
        let assignments = [
            Self.assignment("10", due: nil),
            Self.assignment("soon", due: 2 * Self.hour),
            Self.assignment("2", due: nil),
            Self.assignment("past", due: -Self.hour),
            Self.assignment("later", due: 48 * Self.hour),
        ]

        #expect(assignments.upcomingSorted().map(\.assignmentId) == ["past", "soon", "later", "2", "10"])
        #expect(assignments.unfinished(for: "CS3105301").map(\.assignmentId) == ["past", "soon", "later", "2", "10"])
        #expect(assignments.partitionedByDueDate(now: Self.now).map(\.assignmentId) == ["soon", "later", "past", "2", "10"])
        #expect(assignments.sortedByDueDate(by: >).map(\.assignmentId) == ["later", "soon", "past", "2", "10"])
        assignments.forEach { $0.isArchived = true }
        #expect(assignments.ignoredSorted().map(\.assignmentId) == ["past", "soon", "later", "2", "10"])
    }

    @Test("an undated assignment is never late or overdue, and its date and time left read as a dash")
    func undatedHasNoDeadline() {
        let open = Self.assignment("1", due: nil)
        let handedIn = Self.assignment("2", due: nil)
        handedIn.isCompleted = true
        handedIn.submittedAt = Self.now

        #expect(open.moodleStatus(now: .distantFuture) == .pending)
        #expect(!open.isOverdue)
        #expect(handedIn.moodleStatus(now: .distantFuture) == .submitted)
        #expect(open.dueLabel(now: Self.now) == "\u{2014}")
        #expect(open.listedTimeLines(now: Self.now).isEmpty)
        #expect(handedIn.listedTimeLines(now: Self.now) == [Self.now.dateTimeString(now: Self.now)])
    }

    @Test("Home shows a date to come relative and absolute, a past one absolute only")
    func listedTimeLines() {
        let soon = Self.assignment("soon", due: 20 * Self.hour)
        let past = Self.assignment("past", due: -Self.hour)

        #expect(soon.listedTimeLines(now: Self.now) == [
            soon.dueDate!.relativeTimeString(from: Self.now), soon.dueDate!.dateTimeString(now: Self.now),
        ])
        #expect(past.listedTimeLines(now: Self.now) == [past.dueDate!.dateTimeString(now: Self.now)])
    }

    @Test("the unfinished filter pins undated work by title, dates a submission by its time, and puts other undated rows last")
    func unfinishedOrder() {
        let pinnedB = Self.assignment("B", due: nil, published: -Self.hour)
        let pinnedA = Self.assignment("A", due: nil)
        let handedIn = Self.assignment("handedIn", due: nil)
        handedIn.isCompleted = true
        handedIn.submittedAt = Self.now - Self.hour
        let ignored = Self.assignment("ignored", due: nil)
        ignored.isArchived = true
        let ignoredPast = Self.assignment("ignoredPast", due: -3 * Self.hour)
        ignoredPast.isArchived = true
        let future = Self.assignment("future", due: 2 * Self.hour)

        let order = [future, ignored, pinnedB, ignoredPast, handedIn, pinnedA]
            .homeOrdered(now: Self.now, filter: .incomplete)
            .map(\.assignmentId)
        #expect(order == ["A", "B", "ignoredPast", "handedIn", "future", "ignored"])
    }

    @Test("the filter for all lists undated work among the rest by when it was published, and ends with what has no date at all")
    func everythingByDate() {
        let handedIn = Self.assignment("handedIn", due: nil, published: -9 * Self.hour)
        handedIn.isCompleted = true
        handedIn.submittedAt = Self.now - Self.hour
        let ignored = Self.assignment("ignored", due: nil, published: -4 * Self.hour)
        ignored.isArchived = true

        let order = [
            Self.assignment("B", due: nil), Self.assignment("open", due: nil, published: -2 * Self.hour), ignored,
            Self.assignment("past", due: -3 * Self.hour), handedIn, Self.assignment("future", due: 2 * Self.hour),
            Self.assignment("A", due: nil),
        ]
        .homeOrdered(now: Self.now, filter: .all)
        #expect(order.map(\.assignmentId) == ["future", "handedIn", "open", "past", "ignored", "A", "B"])
        #expect(order[2].listedTimeLines(now: Self.now).isEmpty)
    }

    @Test("an assignment counts as published when it opens for submissions, or else when it was last edited, and a stored one keeps that")
    func publishedAt() throws {
        func record(from: Date?, modified: Date?) -> MoodleAssignmentRecord {
            MoodleAssignmentRecord(
                assignId: 1, cmId: 77, courseId: 1, name: "Essay", dueDate: nil, cutoffDate: nil,
                allowSubmissionsFromDate: from, intro: "", noSubmissions: false, modified: modified
            )
        }
        let opens = Self.now - 5 * Self.hour, edited = Self.now - Self.hour
        let marks = AssignmentMarks(archivedIds: [], ignoredCourses: [], semester: "1151")
        func listed(_ record: MoodleAssignmentRecord) throws -> SDAssignment {
            try #require(AssignmentRecords.assignments(
                from: [record], moodleCoursesById: [:], courseNoByMoodleId: [:], statuses: [:], confirmed: [:], marks: marks
            ).first)
        }
        #expect(try listed(record(from: opens, modified: edited)).publishedAt == opens)
        #expect(try listed(record(from: nil, modified: edited)).publishedAt == edited)
        #expect(try listed(record(from: nil, modified: nil)).publishedAt == nil)
        #expect(try listed(record(from: opens, modified: nil)).moodleCmId == 77)

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let folders = CacheFolders(root: root)
        let files = AssignmentFiles(folders: folders)
        files.saveAssignments([try listed(record(from: opens, modified: nil))])
        #expect(files.loadAssignments().first?.publishedAt == opens)

        folders.cacheFiles.save([CopyWithoutPublishTime(title: "Old")], to: "assignments.json")
        #expect(files.loadAssignments().map(\.title) == ["Old"])
        #expect(files.loadAssignments().first?.publishedAt == nil)
    }

    private struct CopyWithoutPublishTime: Codable {
        var assignmentId = "9"
        var courseNo = ""
        var courseName = ""
        let title: String
        var isCompleted = false
    }

    @Test("an extension gives an undated assignment its due date, and taking it back leaves none")
    func extensionDatesAnUndatedAssignment() {
        let extended = Self.now + 24 * Self.hour
        let assignment = SDAssignment(
            assignmentId: "1", courseNo: "CS3105301", courseName: "Data Structures", title: "Essay", dueDate: nil,
            extensionDueDate: extended
        )
        #expect(assignment.dueDate == extended)

        assignment.extend(to: nil)
        #expect(assignment.dueDate == nil)

        let record = MoodleAssignmentRecord(
            assignId: 1, cmId: 1, courseId: 1, name: "Essay", dueDate: nil, cutoffDate: nil,
            allowSubmissionsFromDate: nil, intro: "", noSubmissions: false
        )
        #expect(MoodleCourseAssignments.Entry(record: record, listed: SDAssignment(
            assignmentId: "1", courseNo: "", courseName: "", title: "Essay", dueDate: nil, extensionDueDate: extended
        )).dueDate == extended)
        #expect(record.dueDate(extendedTo: nil) == nil)
    }

    @Test("the Live Activity and the 48-hour list the server starts activities from leave an undated assignment out")
    func liveActivityLeavesItOut() {
        let undated = Self.assignment("undated", due: nil)
        let dated = Self.assignment("dated", due: 2 * Self.hour)

        #expect(LiveActivityScenarioResolver.earliestUrgentAssignment(
            assignments: [undated], leadTime: 8 * Self.hour, now: Self.now
        ) == nil)
        #expect(LiveActivityScenarioResolver.earliestUrgentAssignment(
            assignments: [undated, dated], leadTime: 8 * Self.hour, now: Self.now
        )?.assignmentId == "dated")

        let inputs = ScheduleSyncService.Inputs(
            courses: [], assignments: [undated, dated], accentHex: 0x4A90E2,
            classPreparingLeadTime: 15 * 60, assignmentLeadTime: 3 * Self.hour,
            showClassPreparing: true, showInClass: true, showAssignmentScenario: true,
            liveActivityAvailable: true, term: "1151"
        )
        let events = ScheduleSyncService.buildEvents(inputs: inputs, now: Self.now, horizonEnd: Self.now + 48 * Self.hour)
        #expect(events.map(\.sourceId) == ["dated"])
    }

    @Test("the calendar has no event for an undated assignment")
    func calendarLeavesItOut() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TestCache(folders: CacheFolders(root: root)).assignments

        AssignmentAnswers.saveMoodleCalendarEvents(
            of: [Self.assignment("undated", due: nil), Self.assignment("dated", due: Self.hour)], in: store, for: testSignIn
        )

        #expect(store.loadCalendarEvents().map(\.eventId) == ["moodle-dated"])
    }

    @MainActor
    private final class Sent {
        var requests: [PushAPI.AssignmentUploadRequest] = []
    }

    @Test("the upload for TigerSync sends an undated assignment without a due time, never a made-up date")
    func uploadLeavesTheDueTimeOut() async throws {
        try await withExclusiveRealDefaults {
            let saved = Defaults[.cloudSyncEnabled]
            let sent = Sent()
            Defaults[.cloudSyncEnabled, for: testSignIn] = true
            AssignmentAnswers.assignmentUploader = { request, _ in sent.requests.append(request) }
            defer {
                Defaults[.cloudSyncEnabled, for: testSignIn] = saved
                AssignmentAnswers.assignmentUploader = nil
            }

            AssignmentAnswers.uploadForReminders(
                [Self.assignment("701", due: nil), Self.assignment("702", due: Self.hour)], for: testSignIn
            )

            let request = try #require(sent.requests.first)
            let body = try #require(
                try JSONSerialization.jsonObject(with: BackendClient.encoder.encode(request)) as? [String: Any]
            )
            let entries = try #require(body["assignments"] as? [[String: Any]])
            #expect(entries.map { $0["moodle_assignment_id"] as? Int } == [701, 702])
            #expect(entries[0]["due_at"] == nil)
            #expect(entries[1]["due_at"] as? String == "2026-09-28T13:53:20Z")
        }
    }
}
