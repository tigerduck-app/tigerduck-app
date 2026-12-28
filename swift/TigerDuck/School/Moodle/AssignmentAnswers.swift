import Foundation

enum AssignmentAnswers {
    static var assignmentUploader: ((PushAPI.AssignmentUploadRequest, SignIn) -> Void)?

    static func saveMoodleCalendarEvents(of assignments: [SDAssignment], in cache: AssignmentStore, for signIn: SignIn) {
        var calendarEvents = cache.loadCalendarEvents()
        calendarEvents.removeAll { $0.source == .moodle }
        calendarEvents.append(contentsOf: assignments.compactMap(AssignmentRecords.moodleCalendarEvent))
        cache.saveCalendarEvents(calendarEvents, for: signIn)
    }

    private static let mostStatusesInARequest = 10

    static func askStatuses(
        of records: [MoodleAssignmentRecord],
        limit: Int = MoodleWebserviceClient.connections,
        fetch: @escaping @Sendable (_ assignIds: [Int]) async throws -> [Int: MoodleSubmissionStatus]
    ) async -> [Int: (status: MoodleSubmissionStatus, askedAt: ContinuousClock.Instant)] {
        let requests = max(limit, (records.count + mostStatusesInARequest - 1) / mostStatusesInARequest)
        let answers = await concurrentMap(records.map(\.assignId).grouped(into: requests), limit: limit) { ids in
            let askedAt = ContinuousClock.now
            return ((try? await fetch(ids)) ?? [:]).mapValues { (status: $0, askedAt: askedAt) }
        }
        return answers.reduce(into: [:]) { all, some in all.merge(some) { first, _ in first } }
    }

    static func uploadForReminders(_ assignments: [SDAssignment], for signIn: SignIn) {
        #if os(iOS)
        guard let upload = assignmentUploader, SyncPolicy.current.uploadsAssignments else { return }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        let entries = assignments.compactMap { a -> PushAPI.AssignmentUploadEntry? in
            guard let id = Int(a.assignmentId) else { return nil }
            return PushAPI.AssignmentUploadEntry(
                moodleAssignmentId: id,
                courseNo: a.courseNo,
                courseName: a.courseName,
                title: a.title,
                dueAt: a.dueDate.map(iso.string(from:)),
                moodleUrl: a.moodleUrl,
                isSubmitted: a.isCompleted,
                grade: nil
            )
        }
        upload(PushAPI.AssignmentUploadRequest(assignments: entries), signIn)
        #endif
    }
}
