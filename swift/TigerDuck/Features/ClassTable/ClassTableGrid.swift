import Foundation
import TigerDuckCore

@MainActor
@Observable
final class ClassTableGrid {
    typealias CellRole = ClassTableCellRole<CourseStore.Course>

    struct CellRoleKey: Hashable {
        let weekday: Int
        let periodIndex: Int
        let withClubs: Bool
    }

    var courses: [CourseStore.Course] = [] {
        didSet { rebuildLookup() }
    }

    /// Drawn where `courses` and the clubs leave room.
    private(set) var withdrawn: [CourseStore.Course] = [] {
        didSet { invalidateCellRoleCache() }
    }

    var courseChanges: SchoolCalendar.Changes = SchoolCalendar.changes

    private(set) var clubs: [Int: [ClubOccurrence]] = [:] {
        didSet { invalidateCellRoleCache() }
    }
    @ObservationIgnored let clubFeed: ClubActivities

    private(set) var showsAllPeriods = ScheduleDisplay.shared.isOn(.allPeriods)
    @ObservationIgnored var cellRoleCache: [CellRoleKey: CellRole] = [:]
    private var courseLookup: [Int: [String: [CourseStore.Course]]] = [:]
    @ObservationIgnored private var periodVisibility: StoreObservation?

    @ObservationIgnored var onCoursesChange: () -> Void = {}

    init(clubFeed: ClubActivities = .shared) {
        self.clubFeed = clubFeed
        periodVisibility = StoreObservation(read: { _ = ScheduleDisplay.shared.isOn(.allPeriods) }) { [weak self] in
            guard let self, ScheduleDisplay.shared.isOn(.allPeriods) != self.showsAllPeriods else { return }
            self.showsAllPeriods.toggle()
            self.invalidateCellRoleCache()
        }
    }

    func show(_ courses: [CourseStore.Course], withdrawn: [CourseStore.Course] = []) {
        self.withdrawn = withdrawn
        self.courses = courses
    }

    func rebuildLookup() {
        var lookup: [Int: [String: [CourseStore.Course]]] = [:]
        for course in courses {
            for (weekday, periods) in course.schedule {
                for period in periods {
                    lookup[weekday, default: [:]][period, default: []].append(course)
                }
            }
        }
        courseLookup = lookup
        cellRoleCache.removeAll(keepingCapacity: true)
        onCoursesChange()
    }

    func showClubs(on days: [Date], of shared: [(id: Int, color: UInt32)]? = nil) {
        let weekdays = Dictionary(days.map { (TaipeiTime.dayKey(for: $0), $0.scheduleWeekday) }) { first, _ in first }
        let shown = Dictionary(grouping: clubFeed.occurrences(on: days, of: shared)) { weekdays[$0.day] ?? 0 }
        if shown != clubs { clubs = shown }
    }

    func invalidateCellRoleCache() {
        cellRoleCache.removeAll(keepingCapacity: true)
    }

    var isEmpty: Bool { courses.isEmpty && withdrawn.isEmpty && clubs.isEmpty }

    var totalCredits: Double {
        courses.reduce(0) { $0 + $1.credits }
    }

    func activeWeekdays(withClubs: Bool) -> [Int] {
        var days = Set<Int>()
        for course in courses + withdrawn {
            for day in course.schedule.keys { days.insert(day) }
        }
        if withClubs { days.formUnion(clubs.filter { !$0.value.isEmpty }.keys) }
        var result = Array(1...5)
        if days.contains(6) { result.append(6) }
        if days.contains(7) { result.append(7) }
        return result.sorted()
    }

    func activePeriods(withClubs: Bool) -> [TimetablePeriod] {
        var periodIds = Set(AppConstants.Periods.defaultVisible)
        if showsAllPeriods {
            periodIds.formUnion(AppConstants.Periods.chronologicalOrder)
        }
        for course in courses + withdrawn {
            for periods in course.schedule.values {
                for p in periods { periodIds.insert(p) }
            }
        }
        if withClubs {
            for club in clubs.values.joined() {
                for period in TimetablePeriod.all {
                    guard let times = period.minutes, club.start < times.end, times.start < club.end else { continue }
                    periodIds.insert(period.id)
                }
            }
        }
        let order = AppConstants.Periods.chronologicalOrder
        return order.filter { periodIds.contains($0) }.compactMap { TimetablePeriod.byId[$0] }
    }

    func course(for weekday: Int, period: String) -> CourseStore.Course? {
        courseLookup[weekday]?[period]?.first
    }

    func courses(for weekday: Int, period: String) -> [CourseStore.Course] {
        courseLookup[weekday]?[period] ?? []
    }

    func cellRole(weekday: Int, periodIndex: Int, withClubs: Bool) -> CellRole {
        let key = CellRoleKey(weekday: weekday, periodIndex: periodIndex, withClubs: withClubs)
        if let cached = cellRoleCache[key] { return cached }
        let free = withdrawnSchedules(withClubs: withClubs)
        let role = ClassTableLayout.cellRole(
            courses: courses + withdrawn,
            periodIds: activePeriods(withClubs: withClubs).map(\.id),
            weekday: weekday,
            periodIndex: periodIndex,
            keyOf: { $0.courseNo },
            scheduleOf: { $0.isWithdrawn ? free[$0.courseNo] ?? [:] : $0.schedule }
        )
        cellRoleCache[key] = role
        return role
    }

    /// The first of two withdrawn courses takes a period they share.
    private func withdrawnSchedules(withClubs: Bool) -> [String: [Int: [String]]] {
        var taken = Set<[String]>()
        return withdrawn.reduce(into: [:]) { schedules, course in
            for (weekday, periods) in course.schedule {
                schedules[course.courseNo, default: [:]][weekday] = periods.filter { period in
                    courses(for: weekday, period: period).isEmpty
                        && !(withClubs && clubMeets(weekday: weekday, period: period))
                        && taken.insert(["\(weekday)", period]).inserted
                }
            }
        }
    }

    private func clubMeets(weekday: Int, period: String) -> Bool {
        guard let times = TimetablePeriod.byId[period]?.minutes else { return false }
        return clubs[weekday]?.contains { $0.start < times.end && times.start < $0.end } == true
    }

    func tripleConflict(adding candidate: CourseStore.Course) -> TripleConflictError? {
        for (weekday, periodIds) in candidate.schedule {
            for pid in periodIds {
                let existing = courses(for: weekday, period: pid)
                if existing.count >= 2 {
                    return TripleConflictError(
                        weekday: weekday,
                        periodId: pid,
                        newCourseName: candidate.displayName,
                        existingA: existing[0],
                        existingB: existing[1]
                    )
                }
            }
        }
        return nil
    }
}

struct TripleConflictError: Identifiable {
    let id = UUID()
    let weekday: Int
    let periodId: String
    let newCourseName: String
    let existingA: CourseStore.Course
    let existingB: CourseStore.Course
}
