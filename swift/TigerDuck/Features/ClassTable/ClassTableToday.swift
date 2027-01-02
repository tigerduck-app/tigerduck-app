import Foundation
import TigerDuckCore

@MainActor
@Observable
final class ClassTableToday {
    var courses: [CourseStore.Course] = []
    private var classDayRevision = 0
    @ObservationIgnored private let minuteTicker = MinuteTicker()
    @ObservationIgnored private let isClassDay: (Date) -> Bool
    // `nonisolated(unsafe)` lets `deinit`, nonisolated even on a `@MainActor`
    // class, read it to remove the observer. Without `@ObservationIgnored`
    // the `@Observable` macro makes the storage computed and strips the modifier.
    @ObservationIgnored
    private nonisolated(unsafe) var holidayObserver: Any?

    init(isClassDay: @escaping (Date) -> Bool) {
        self.isClassDay = isClassDay
        holidayObserver = NotificationCenter.default.addObserver(
            forName: AppConstants.holidayNotifyDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.classDayRevision &+= 1 }
        }
    }

    deinit {
        if let observer = holidayObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func reload() {
        courses = CanonicalCourseProvider().currentCourses()
    }

    var todayCourses: [CourseStore.Course] {
        _ = AppClockState.shared.version
        _ = minuteTicker.tick
        _ = classDayRevision
        guard isClassDay(AppClock.now()) else { return [] }
        return courses.coursesForToday()
    }

    /// The weekdays of the week from `now` on a holiday whose classes are not kept: the user's own
    /// choice on their table, none on someone else's.
    func holidayWeekdays(_ weekdays: [Int], now: Date, ownTable: Bool) -> Set<Int> {
        _ = classDayRevision
        return Self.holidayWeekdays(weekdays, today: now, term: SchoolCalendar.term(SchoolTerms.ofClasses, ownTable: ownTable))
    }

    static func holidayWeekdays(_ weekdays: [Int], today: Date, term: SchoolCalendar.Term?) -> Set<Int> {
        guard let term else { return [] }
        return Set(weekdays.filter {
            term.quietDays.suppressesClasses(on: ClassTableViewModel.nextDate(onWeekday: $0, from: today))
        })
    }

    func ongoingCourses(changes: SchoolCalendar.Changes) -> [OngoingCourseInfo] {
        _ = AppClockState.shared.version
        _ = minuteTicker.tick
        return courses.ongoingCourses(at: AppClock.now(), changes: changes)
    }
}
