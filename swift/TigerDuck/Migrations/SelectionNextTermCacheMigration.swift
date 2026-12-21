import Foundation

/// The school's list rows carry no term, so cached course-selection answers and the courses fetched
/// from them may hold another term's courses than the one they are saved under.
enum SelectionNextTermCacheMigration {
    private static let doneKey = "SelectionNextTermCacheMigration.v1.done"

    static func runIfNeeded() {
        guard !AppUserDefaults.standard.bool(forKey: doneKey) else { return }
        defer { AppUserDefaults.standard.set(true, forKey: doneKey) }
        CourseSelectionService.invalidateEnrolledCoursesCache()
        CourseStore.shared.clearCourses(
            semester: SemesterCatalog.selectionSemesterCode(), for: AccountSession.school.currentSignIn
        )
    }
}
