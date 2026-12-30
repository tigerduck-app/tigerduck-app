import Foundation

/// A pen pal's assignment as the course sheet opens it: the viewer is not in the course on
/// Moodle, so the description is all there is to show. The backend sends it as text.
nonisolated struct SharedAssignment: Hashable {
    let id: String
    let courseNo: String
    let semester: String
    let title: String
    let due: Date?
    let description: String
}

/// What a pen pal shares of their unfinished assignments.
@MainActor
struct SharedAssignments {
    private static let idPrefix = "pen-pal-"

    private let person: ImportedPerson
    private let unfinished: [PenPalRefresh.Assignments.Element]

    /// Nil until they are read. The Mac's course sheet has no page for a description, so it lists none.
    init?(of person: ImportedPerson?) {
        #if os(iOS)
        guard let person, person.penPal?.mayRead(.assignments) == true,
              let read = PenPalRefresh.shared.assignments[person.id] else { return nil }
        self.person = person
        unfinished = read.unfinished
        #else
        return nil
        #endif
    }

    /// The rows take the type of the student's own assignments. These belong to no model context
    /// and must never be inserted into one.
    var listed: [AssignmentStore.Assignment] {
        unfinished.map { shared in
            AssignmentStore.Assignment(
                assignmentId: Self.idPrefix + String(shared.id), courseNo: shared.courseNo,
                courseName: person.courses(in: shared.semester).first { $0.courseNo == shared.courseNo }?.displayName ?? "",
                title: shared.title, dueDate: shared.dueAt, cutoffDate: shared.cutoffAt, semester: shared.semester
            )
        }
        .sortedByDueDate()
    }

    func opened(_ listed: AssignmentStore.Assignment) -> SharedAssignment? {
        guard let shared = unfinished.first(where: { Self.idPrefix + String($0.id) == listed.assignmentId }) else { return nil }
        return SharedAssignment(
            id: listed.assignmentId, courseNo: shared.courseNo, semester: shared.semester,
            title: listed.displayTitle, due: shared.dueAt, description: shared.description
        )
    }

    /// Nil once the pen pal no longer shares it, which closes a page still showing it.
    func current(_ shared: SharedAssignment) -> SharedAssignment? {
        listed.lazy.compactMap(opened).first { $0.id == shared.id }
    }
}

extension ShownPersonModel {
    private var shared: SharedAssignments? { SharedAssignments(of: shownPerson) }

    func hasAssignment(courseNo: String, semester: String) -> Bool {
        !assignments(courseNo: courseNo, semester: semester).isEmpty
    }

    func assignments(courseNo: String, semester: String) -> [AssignmentStore.Assignment] {
        shared?.listed.filter { $0.courseNo == courseNo && $0.semester == semester } ?? []
    }

    func sharedAssignment(_ listed: AssignmentStore.Assignment) -> SharedAssignment? { shared?.opened(listed) }

    func current(_ assignment: SharedAssignment) -> SharedAssignment? { shared?.current(assignment) }
}
