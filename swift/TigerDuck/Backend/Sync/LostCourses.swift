import Defaults
import Foundation
import os

/// The backend deletes an account's courses, their deletions and its term resets once no device
/// syncs courses, and keeps only the time of the last reset of every term. A pull would then take
/// each term for a reset one.
enum LostCourses {
    typealias Term = (semester: String, fetched: [SDCourse], userAdded: [SDCourse])
    typealias Hide = (semester: String, courseNo: String)

    /// The snapshot the re-enable check compares: fetched again once this device's courses are back.
    /// Turning course sync off is what makes the backend delete them, so the switches go first.
    static func snapshot(
        from app: AppEnvironment, for signIn: SignIn, checksCourses: () -> Bool
    ) async throws -> (fetched: [String: Any], deleting: Set<String>) {
        let coordinator = app.cloudSyncCoordinator
        await coordinator.awaitTransitions()
        for request in await app.pushCoordinator.registration.switchesUnderWay { _ = try? await request.value }
        let fetch = {
            try await coordinator.courseDeletes(around: { try await app.pushCoordinator.fetchFullSync(for: signIn) })
        }
        // As old as the snapshot, so an edit another device makes after it is the later one.
        let readAt = EditTime.now()
        let snapshot = try await fetch()
        guard app.fullSync.mayWrite(for: signIn), SyncPolicy.current.uploadsCourses, checksCourses() else { return snapshot }
        let missing = missing(
            from: snapshot.fetched, held: ReenableAnswer.localTerms(), hidden: Set(CourseStore.shared.loadDeletedCourseNos()),
            lastSeenReset: Defaults[.lastSeenCoursesResetAt]
        )
        guard !missing.terms.isEmpty || !missing.hides.isEmpty else { return snapshot }
        AppLogger.sync.info("[reenable] the backend holds nothing of \(missing.terms.map(\.semester), privacy: .public), sending it back")
        try await sendBack(
            missing, after: app.firstPullGate, on: app.pushCoordinator, madeAt: readAt, for: signIn,
            while: { SyncPolicy.current.uploadsCourses },
            queueDelete: { await coordinator.enqueueCourseDelete(semester: $0.semester, courseNo: $0.courseNo, at: $1, for: signIn) },
            noteAdded: coordinator.noteCourseAddLanded
        )
        return missing.terms.isEmpty ? snapshot : try await fetch()
    }

    static func missing(
        from snapshot: [String: Any], held terms: [Term], hidden: Set<String>, lastSeenReset: Date?
    ) -> (terms: [Term], hides: [Hide]) {
        let wasReset = CourseReset.decide(
            server: FullSyncRunner.backendDate(snapshot["courses_reset_at"]), lastSeen: lastSeenReset, takesCourses: true
        ).apply
        guard let rows = snapshot["courses"] as? [[String: Any]], !wasReset else { return ([], []) }
        let listed = courses(in: rows)
        let deleted = courses(in: snapshot["course_tombstones"] as? [[String: Any]] ?? [])
        let resets = snapshot["term_resets"] as? [String: Any] ?? [:]
        var missing: (terms: [Term], hides: [Hide]) = ([], [])
        for (semester, fetched, userAdded) in terms where resets[semester] == nil && listed[semester] == nil {
            let hiddenNos = CourseTombstone.courseNos(hiddenIn: semester, in: hidden)
            let deletedNos = deleted[semester] ?? []
            missing.hides += hiddenNos.subtracting(deletedNos).sorted().map { (semester, $0) }
            let isKept = { (course: SDCourse) in !hiddenNos.union(deletedNos).contains(course.courseNo) }
            let kept = (semester: semester, fetched: fetched.filter(isKept), userAdded: userAdded.filter(isKept))
            if !kept.fetched.isEmpty || !kept.userAdded.isEmpty { missing.terms.append(kept) }
        }
        return missing
    }

    private static func courses(in rows: [[String: Any]]) -> [String: Set<String>] {
        rows.reduce(into: [:]) { courses, row in
            guard let semester = row["semester"] as? String, let courseNo = row["course_no"] as? String else { return }
            courses[semester, default: []].insert(courseNo)
        }
    }

    static func sendBack(
        _ missing: (terms: [Term], hides: [Hide]), after firstPull: FirstPullGate, on backend: some CourseSyncBackend,
        madeAt: EditTime, for signIn: SignIn, while syncs: () -> Bool,
        queueDelete: (_ hide: Hide, _ stamp: Date) async -> Void, noteAdded: (_ key: String) -> Void
    ) async throws {
        guard await firstPull.waitForPull(signIn) == .pulled else { throw FullSyncAbandoned() }
        for hide in missing.hides where syncs() { await queueDelete(hide, madeAt.wall) }
        for (semester, fetched, userAdded) in missing.terms where syncs() {
            let adds = ReenableAnswer.handAdds(in: semester, fetched: fetched, userAdded: userAdded)
            var request = SchoolDataUploader.courseUploadRequest(fetched + userAdded, semester: semester)
            if !adds.isEmpty { request.handAddedCourses = adds }
            try await backend.uploadCourses(request, addedAt: adds.isEmpty ? nil : madeAt, for: signIn)
            guard signIn.isCurrent else { throw FullSyncAbandoned() }
            for course in userAdded { noteAdded(CourseTombstone.key(semester: semester, courseNo: course.courseNo)) }
        }
    }
}
