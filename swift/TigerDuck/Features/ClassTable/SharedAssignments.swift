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

extension ShownPersonModel {
    private static let idPrefix = "pen-pal-"

    /// The Mac's course sheet has no page for a description, so it lists none.
    private func unfinished(courseNo: String, semester: String) -> [PenPalRefresh.Assignments.Element] {
        #if os(iOS)
        guard let person = shownPerson, person.penPal?.mayRead(.assignments) == true else { return [] }
        return PenPalRefresh.shared.assignments[person.id]?.unfinished(courseNo: courseNo, semester: semester) ?? []
        #else
        return []
        #endif
    }

    func hasAssignment(courseNo: String, semester: String) -> Bool {
        !unfinished(courseNo: courseNo, semester: semester).isEmpty
    }

    /// The course sheet's rows take the type of the student's own assignments. These belong to
    /// no model context and must never be inserted into one.
    func assignments(courseNo: String, semester: String) -> [AssignmentStore.Assignment] {
        unfinished(courseNo: courseNo, semester: semester).map {
            AssignmentStore.Assignment(
                assignmentId: Self.idPrefix + String($0.id), courseNo: $0.courseNo, courseName: "", title: $0.title,
                dueDate: $0.dueAt, cutoffDate: $0.cutoffAt, semester: $0.semester
            )
        }
        .sortedByDueDate()
    }

    func sharedAssignment(_ listed: AssignmentStore.Assignment) -> SharedAssignment? {
        guard listed.assignmentId.hasPrefix(Self.idPrefix), let semester = listed.semester else { return nil }
        return unfinished(courseNo: listed.courseNo, semester: semester)
            .first { Self.idPrefix + String($0.id) == listed.assignmentId }
            .map {
                SharedAssignment(
                    id: listed.assignmentId, courseNo: listed.courseNo, semester: semester,
                    title: listed.displayTitle, due: $0.dueAt, description: $0.description
                )
            }
    }

    /// Nil once the pen pal no longer shares it, which closes a page still showing it.
    func current(_ shared: SharedAssignment) -> SharedAssignment? {
        assignments(courseNo: shared.courseNo, semester: shared.semester).lazy.compactMap(sharedAssignment).first { $0.id == shared.id }
    }
}
