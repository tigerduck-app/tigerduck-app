import Foundation

nonisolated enum SchoolTerms {
    /// The term in session today, or the one the calendar estimates.
    static var current: String { CourseSelectionService.currentSemesterCode() }

    /// The terms the class table offers, newest first.
    static func available() -> [String] { SemesterCatalog.availableSemesters() }

    /// The term picked before, or else the current one.
    static func selected(storedPick: String?) -> String {
        storedPick ?? current
    }

    static func isCourseNo(_ text: Substring) -> Bool { CourseSelectionService.isCourseNo(text) }
}
