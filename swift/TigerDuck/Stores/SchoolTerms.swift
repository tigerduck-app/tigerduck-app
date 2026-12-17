import Foundation

nonisolated enum SchoolTerms {
    /// The term in session today, or the one the calendar estimates.
    static var current: String { CourseSelectionService.currentSemesterCode() }

    /// The terms the class table offers, newest first.
    static func available() -> [String] { SemesterCatalog.availableSemesters() }

    /// The current term when the backend calendar names it; nil while only the month estimate can.
    static var confirmedCurrent: String? { AcademicCalendar.cached.currentTerm(on: AppClock.now())?.code }

    /// The term picked before, or else the current one.
    static func selected(storedPick: String?) -> String {
        storedPick ?? current
    }

    static func isCourseNo(_ text: Substring) -> Bool { CourseSelectionService.isCourseNo(text) }
}
