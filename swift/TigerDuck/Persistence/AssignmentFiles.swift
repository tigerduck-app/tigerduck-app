import Foundation

typealias ClosedUnsubmittedAnswerTimes = [String: Date]

final class AssignmentFiles: AccountScoped {
    private let cache: JSONFiles
    private let persistent: JSONFiles

    init(folders: CacheFolders = .app) {
        cache = folders.cacheFiles
        persistent = folders.persistentFiles
    }

    static func forgetAccount(in storage: AccountStorage) {
        storage.folders.cacheFiles.remove("assignments.json")
        storage.folders.cacheFiles.remove("closed_unsubmitted_assignments.json")
        storage.folders.persistentFiles.remove("archived_assignments.json")
        storage.folders.persistentFiles.remove("locally_completed_assignments.json")
        storage.folders.persistentFiles.remove("ignored_courses.json")
    }

    func saveAssignments(_ assignments: [SDAssignment]) {
        cache.save(assignments.map { CachedAssignment(from: $0) }, to: "assignments.json")
    }

    func loadAssignments(semester: String = CourseSelectionService.currentSemesterCode()) -> [SDAssignment] {
        let dtos: [CachedAssignment] = cache.load("assignments.json") ?? []
        let marks = assignmentMarks(semester: semester)
        return dtos.map { marks.apply(to: $0.toSDAssignment()) }
    }

    func assignmentMarks(semester: String) -> AssignmentMarks {
        AssignmentMarks(
            archivedIds: loadArchivedAssignmentIds(),
            locallyCompletedIds: loadLocallyCompletedAssignmentIds(),
            ignoredCourses: loadIgnoredAssignmentCourses(),
            semester: semester
        )
    }

    func loadClosedUnsubmittedAssignments() -> ClosedUnsubmittedAnswerTimes {
        cache.load("closed_unsubmitted_assignments.json") ?? [:]
    }

    func replaceClosedUnsubmittedAssignments(_ closed: ClosedUnsubmittedAnswerTimes) {
        cache.save(closed, to: "closed_unsubmitted_assignments.json")
    }

    func loadIgnoredAssignmentCourses() -> Set<String> {
        let keys: [String] = persistent.load("ignored_courses.json") ?? []
        return Set(keys)
    }

    func replaceIgnoredAssignmentCourses(_ keys: Set<String>) {
        persistent.save(keys.sorted(), to: "ignored_courses.json")
    }

    func setAssignmentsIgnored(_ ignored: Bool, semester: String, courseNo: String) {
        var keys = loadIgnoredAssignmentCourses()
        let key = CourseTombstone.key(semester: semester, courseNo: courseNo)
        if ignored { keys.insert(key) } else { keys.remove(key) }
        replaceIgnoredAssignmentCourses(keys)
    }

    func clearIgnoredAssignmentCourses(semester: String) {
        let prefix = CourseTombstone.key(semester: semester, courseNo: "")
        replaceIgnoredAssignmentCourses(loadIgnoredAssignmentCourses().filter { !$0.hasPrefix(prefix) })
    }

    func addArchivedAssignmentId(_ id: String) {
        replaceArchivedAssignmentIds(loadArchivedAssignmentIds().union([id]))
    }

    func removeArchivedAssignmentId(_ id: String) {
        replaceArchivedAssignmentIds(loadArchivedAssignmentIds().subtracting([id]))
    }

    func loadArchivedAssignmentIds() -> Set<String> {
        let ids: [String] = persistent.load("archived_assignments.json") ?? []
        return Set(ids)
    }

    func replaceArchivedAssignmentIds(_ ids: Set<String>) {
        persistent.save(Array(ids), to: "archived_assignments.json")
    }

    func addLocallyCompletedAssignmentId(_ id: String) {
        replaceLocallyCompletedAssignmentIds(loadLocallyCompletedAssignmentIds().union([id]))
    }

    func removeLocallyCompletedAssignmentId(_ id: String) {
        replaceLocallyCompletedAssignmentIds(loadLocallyCompletedAssignmentIds().subtracting([id]))
    }

    func loadLocallyCompletedAssignmentIds() -> Set<String> {
        let ids: [String] = persistent.load("locally_completed_assignments.json") ?? []
        return Set(ids)
    }

    func replaceLocallyCompletedAssignmentIds(_ ids: Set<String>) {
        persistent.save(Array(ids), to: "locally_completed_assignments.json")
    }
}

struct AssignmentMarks {
    let archivedIds: Set<String>
    let locallyCompletedIds: Set<String>
    let ignoredCourses: Set<String>
    let semester: String

    /// A submitted assignment is neither ignored nor marked complete, whatever marks it kept from
    /// before Moodle saw the submission; it still knows its course is ignored.
    func apply(to assignment: SDAssignment) -> SDAssignment {
        let term = assignment.semester ?? semester
        assignment.isIgnoredByCourse = ignoredCourses.contains(CourseTombstone.key(semester: term, courseNo: assignment.courseNo))
        guard !assignment.isCompleted else { return assignment }
        if archivedIds.contains(assignment.assignmentId) { assignment.isArchived = true }
        if locallyCompletedIds.contains(assignment.assignmentId) { assignment.isLocallyCompleted = true }
        if assignment.isIgnoredByCourse {
            assignment.isArchived = true
            assignment.isLocallyCompleted = false
        }
        return assignment
    }
}

private struct CachedAssignment: Codable {
    let assignmentId: String
    let courseNo: String
    let courseName: String
    let title: String
    let dueDate: Date?
    let isCompleted: Bool
    let moodleUrl: String?
    let cutoffDate: Date?
    let submittedAt: Date?
    let originalDueDate: Date?
    let extensionDueDate: Date?
    let semester: String?

    init(from assignment: SDAssignment) {
        assignmentId = assignment.assignmentId
        courseNo = assignment.courseNo
        courseName = assignment.courseName
        title = assignment.title
        dueDate = assignment.dueDate
        isCompleted = assignment.isCompleted
        moodleUrl = assignment.moodleUrl
        cutoffDate = assignment.cutoffDate
        submittedAt = assignment.submittedAt
        originalDueDate = assignment.originalDueDate
        extensionDueDate = assignment.extensionDueDate
        semester = assignment.semester
    }

    func toSDAssignment() -> SDAssignment {
        SDAssignment(
            assignmentId: assignmentId,
            courseNo: courseNo,
            courseName: courseName,
            title: title,
            // Without originalDueDate, dueDate is Moodle's own date unless an extension set it.
            dueDate: originalDueDate ?? (extensionDueDate == nil ? dueDate : nil),
            isCompleted: isCompleted,
            moodleUrl: moodleUrl,
            cutoffDate: cutoffDate,
            submittedAt: submittedAt,
            extensionDueDate: extensionDueDate,
            semester: semester
        )
    }
}

