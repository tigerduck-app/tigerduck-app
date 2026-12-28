import Foundation
import os
import Testing
@testable import TigerDuck

@MainActor
struct AssignmentStatusRequestTests {
    private nonisolated static let askTime = Date(timeIntervalSince1970: 1_790_000_000)

    private static func record(_ id: Int, cutoff: Date?, due: Date? = askTime) -> MoodleAssignmentRecord {
        MoodleAssignmentRecord(
            assignId: id, cmId: id, courseId: 1, name: "HW\(id)", dueDate: due, cutoffDate: cutoff,
            allowSubmissionsFromDate: nil, intro: "", noSubmissions: false
        )
    }

    private static func status(_ id: Int, submitted: Bool) -> MoodleSubmissionStatus {
        MoodleSubmissionStatus(
            assignId: id, submissionStatus: submitted ? "submitted" : "new", gradingStatus: nil, submittedAt: nil
        )
    }

    @Test("each answer keeps when its own request went out, and a request that fails leaves out only its own")
    func eachAnswerKeepsItsAskTime() async throws {
        let started = OSAllocatedUnfairLock<[[Int]: ContinuousClock.Instant]>(initialState: [:])
        let records = (1...25).map { Self.record($0, cutoff: nil) }

        let answers = await AssignmentAnswers.askStatuses(of: records, limit: 1) { ids in
            started.withLock { $0[ids] = .now }
            try await Task.sleep(for: .milliseconds(5))
            guard !ids.contains(25) else { throw URLError(.timedOut) }
            return Dictionary(uniqueKeysWithValues: ids.map { id in
                (id, MoodleSubmissionStatus(
                    assignId: id, submissionStatus: id == 9 ? "submitted" : "new", gradingStatus: nil, submittedAt: nil
                ))
            })
        }

        #expect(answers.keys.sorted() == Array(1...16))
        #expect(answers[9]?.status.isSubmitted == true)
        let firstStarted = try #require(started.withLock { $0[Array(1...8)] })
        #expect(try #require(answers[9]?.askedAt) > firstStarted)
    }

    @Test("the assignments are spread over the requests at once, and no request asks about more than ten")
    func statusesAreAskedTogether() async {
        for (count, sizes) in [(0, []), (4, [1, 1, 1, 1]), (34, [5, 6, 6, 5, 6, 6]), (61, [8, 9, 9, 8, 9, 9, 9])] {
            let asked = OSAllocatedUnfairLock<[[Int]]>(initialState: [])
            _ = await AssignmentAnswers.askStatuses(of: (0..<count).map { Self.record($0, cutoff: nil) }, limit: 6) { ids in
                asked.withLock { $0.append(ids) }
                return [:]
            }
            let requests = asked.withLock { $0 }.sorted { $0[0] < $1[0] }
            #expect(requests.map(\.count) == sizes)
            #expect(requests.flatMap { $0 } == Array(0..<count))
        }
    }

    @Test("a closed assignment is not asked about again until its cutoff moves past the answer")
    func closedAssignmentsAreSkipped() {
        let records = [
            Self.record(1, cutoff: nil),
            Self.record(2, cutoff: Self.askTime - 60),
            Self.record(3, cutoff: Self.askTime + 60),
            Self.record(4, cutoff: nil),
        ]
        let closed = ["2": Self.askTime, "3": Self.askTime, "4": Self.askTime]
        let asked = AssignmentRecords.recordsToAskAbout(records, confirmed: [:], closed: closed)
        #expect(asked.map(\.assignId) == [1, 3, 4])
    }

    private static func noSubmissions(_ id: Int, cutoff: Date? = nil) -> MoodleAssignmentRecord {
        MoodleAssignmentRecord(
            assignId: id, cmId: id, courseId: 1, name: "Midterm scores", dueDate: nil, cutoffDate: cutoff,
            allowSubmissionsFromDate: nil, intro: "", noSubmissions: true
        )
    }

    @Test("a confirmed record is left out, and an undated or no-submission one is asked about")
    func confirmedRecordsAreLeftOut() {
        let records = [Self.record(1, cutoff: nil), Self.record(2, cutoff: nil, due: nil), Self.noSubmissions(3)]
        #expect(AssignmentRecords.recordsToAskAbout(records, confirmed: ["1": Self.askTime], closed: [:]).map(\.assignId) == [2, 3])
    }

    @Test("an assignment that takes no submission is listed, and done once it has a grade")
    func noSubmissionAssignmentIsDoneOnceGraded() {
        var graded = Self.status(2, submitted: false)
        graded.hasGrade = true
        var gradedHomework = Self.status(3, submitted: false)
        gradedHomework.hasGrade = true

        let rows = AssignmentRecords.assignments(
            from: [Self.noSubmissions(1), Self.noSubmissions(2), Self.record(3, cutoff: nil)],
            moodleCoursesById: [:], courseNoByMoodleId: [:],
            statuses: [1: Self.status(1, submitted: false), 2: graded, 3: gradedHomework],
            confirmed: [:],
            marks: AssignmentMarks(archivedIds: [], ignoredCourses: [], semester: "1151")
        )

        #expect(rows.map(\.assignmentId) == ["1", "2", "3"])
        #expect(rows.map(\.isCompleted) == [false, true, false])
    }

    @Test("an assignment that stopped taking submissions drops its submission time and cutoff, and is asked about again")
    func assignmentChangedToNoSubmissions() {
        let askedAt = Self.askTime
        let record = Self.noSubmissions(1, cutoff: askedAt - 60)
        let confirmed = ["1": askedAt - 3600]

        let rows = AssignmentRecords.assignments(
            from: [record], moodleCoursesById: [:], courseNoByMoodleId: [:],
            statuses: [1: Self.status(1, submitted: true)], confirmed: confirmed,
            marks: AssignmentMarks(archivedIds: [], ignoredCourses: [], semester: "1151")
        )

        #expect(rows.map(\.isCompleted) == [false])
        #expect(rows.map(\.submittedAt) == [nil])
        #expect(rows.map(\.cutoffDate) == [nil])
        #expect(AssignmentRecords.recordsToAskAbout([record], confirmed: confirmed, closed: [:]).map(\.assignId) == [1])
    }

    @Test("a cutoff does not close an assignment that takes no submission, also one closed while it took them")
    func noSubmissionAssignmentStaysOpen() {
        let askedAt = Self.askTime
        let records = [Self.noSubmissions(1, cutoff: askedAt - 60), Self.noSubmissions(2, cutoff: askedAt - 60)]
        let closedBefore = ["2": askedAt - 30]

        let closed = AssignmentRecords.closedUnsubmitted(
            records: records, statuses: [1: Self.status(1, submitted: false)], askedAt: askedAt, kept: closedBefore
        )

        #expect(closed.isEmpty)
        #expect(AssignmentRecords.recordsToAskAbout(records, confirmed: [:], closed: closedBefore).map(\.assignId) == [1, 2])
    }

    @Test("only an unsubmitted answer asked for after the cutoff closes an assignment")
    func closingNeedsAnAnswerAfterTheCutoff() {
        let askedAt = Self.askTime
        let records = [
            Self.record(1, cutoff: askedAt - 60),
            Self.record(2, cutoff: askedAt + 60),
            Self.record(3, cutoff: nil),
            Self.record(4, cutoff: askedAt - 60),
            Self.record(5, cutoff: askedAt - 60),
        ]
        let statuses = [
            1: Self.status(1, submitted: false),
            2: Self.status(2, submitted: false),
            3: Self.status(3, submitted: false),
            4: Self.status(4, submitted: true),
        ]
        let closed = AssignmentRecords.closedUnsubmitted(
            records: records, statuses: statuses, askedAt: askedAt, kept: [:]
        )
        #expect(closed == ["1": askedAt])
    }

    @Test("an extension past the answer keeps an assignment open after its cutoff")
    func extensionKeepsItOpen() {
        let askedAt = Self.askTime
        var extended = Self.status(1, submitted: false)
        extended.extensionDueDate = askedAt + 86_400
        var lapsed = Self.status(2, submitted: false)
        lapsed.extensionDueDate = askedAt - 30
        let closed = AssignmentRecords.closedUnsubmitted(
            records: [Self.record(1, cutoff: askedAt - 60), Self.record(2, cutoff: askedAt - 60)],
            statuses: [1: extended, 2: lapsed], askedAt: askedAt, kept: [:]
        )
        #expect(closed == ["2": askedAt])
    }

    @Test("an unanswered assignment stays closed while its cutoff does, and one no longer listed drops out")
    func unansweredAssignmentsKeepTheirTime() {
        let earlier = Self.askTime - 3600
        let records = [
            Self.record(1, cutoff: earlier - 60),
            Self.record(2, cutoff: earlier - 60),
            Self.record(3, cutoff: earlier + 60),
        ]
        let closed = AssignmentRecords.closedUnsubmitted(
            records: records, statuses: [2: Self.status(2, submitted: true)], askedAt: Self.askTime,
            kept: ["1": earlier, "2": earlier, "3": earlier, "9": earlier]
        )
        #expect(closed == ["1": earlier])
    }

    @MainActor
    private final class Tracker {
        var running = 0
        var mostAtOnce = 0
    }

    @Test("at most the limit runs at once, and the results keep the input order")
    func concurrentMapIsBoundedAndOrdered() async {
        let tracker = Tracker()
        let items = Array(0..<10)
        let doubled = await concurrentMap(items, limit: 4) { @MainActor item in
            tracker.running += 1
            tracker.mostAtOnce = max(tracker.mostAtOnce, tracker.running)
            try? await Task.sleep(for: .milliseconds(10 * (10 - item)))
            tracker.running -= 1
            return item * 2
        }
        #expect(doubled == items.map { $0 * 2 })
        #expect(tracker.mostAtOnce == 4)
    }

    @Test("fewer items than the limit all run, and none gives none")
    func concurrentMapSmallInputs() async {
        #expect(await concurrentMap([1, 2], limit: 4) { $0 + 1 } == [2, 3])
        #expect(await concurrentMap([Int](), limit: 4) { $0 }.isEmpty)
    }
}
