import Foundation
import Observation

/// The courses a post is under way for, across every list: a page left and opened again gets a
/// new list while the earlier one may still be posting.
@Observable
@MainActor
final class CourseEvaluationClaims {
    static let shared = CourseEvaluationClaims()

    private(set) var courses: Set<String> = []

    /// Claims the courses no post holds yet and returns them.
    func claim(_ courseNos: some Sequence<String>) -> Set<String> {
        let taken = Set(courseNos).subtracting(courses)
        courses.formUnion(taken)
        return taken
    }

    func release(_ courseNos: some Sequence<String>) {
        courses.subtract(courseNos)
    }
}
