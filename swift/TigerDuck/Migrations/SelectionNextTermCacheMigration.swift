import Foundation

/// Course-selection lists and the courses fetched from them before the next term's list was read
/// from D03 may hold the term in session's courses under the next term.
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
