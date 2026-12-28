import Foundation
import TigerDuckCore

nonisolated enum SchoolTerms {
    /// The term in session today, or the one the calendar estimates.
    static var current: String { CourseSelectionService.currentSemesterCode() }

    /// The terms the class table offers, newest first.
    static func available() -> [String] { SemesterCatalog.availableSemesters() }

    /// The current term when the backend calendar names one that has begun; nil while only the month
    /// estimate can, or every term it lists is still to come.
    static var confirmedCurrent: String? {
        let today = AcademicCalendar.startOfDay(AppClock.now())
        guard let term = AcademicCalendar.cached.currentTerm(on: today), term.start <= today else { return nil }
        return term.code
    }

    /// The term the user's own class table opens on: the one picked last, or else the current one.
    /// A term picked on someone else's class table may be missing from it; the nearest one opens then.
    static func selected(storedPick: String?) -> String {
        guard let storedPick else { return current }
        return AcademicTerm.nearest(to: storedPick, in: available() + [current]) ?? current
    }

    static func isCourseNo(_ text: Substring) -> Bool { CourseSelectionService.isCourseNo(text) }
}
