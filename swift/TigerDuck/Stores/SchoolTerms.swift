import Foundation
import TigerDuckCore

nonisolated enum SchoolTerms {
    @TaskLocal static var byDateForTesting: String?

    /// The term the class table opens on and pen pals' switches divide at, by the school's fixed
    /// dates. Classes, reminders and assignments follow `ofClasses`.
    static var byDate: String { byDateForTesting ?? AcademicTerm.byDate(on: AppClock.now()).code }

    /// The term whose classes began last, a summer one included.
    static var ofClasses: String { CourseSelectionService.semesterCode(on: AppClock.now()) }

    static var inUse: [String] { byDate == ofClasses ? [byDate] : [byDate, ofClasses] }

    /// The terms the class table offers, newest first.
    static func available() -> [String] { SemesterCatalog.availableSemesters() }

    /// The term the user's own class table opens on: the one picked last, or else the current one.
    /// A term picked on someone else's class table may be missing from it; the nearest one opens then.
    static func selected(storedPick: String?) -> String {
        guard let storedPick else { return byDate }
        return AcademicTerm.nearest(to: storedPick, in: available() + [byDate]) ?? byDate
    }

    static func isCourseNo(_ text: Substring) -> Bool { CourseSelectionService.isCourseNo(text) }
}
