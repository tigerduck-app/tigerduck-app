import Foundation
import TigerDuckCore

@MainActor
@Observable
final class CalendarViewModel {
    var events: [AssignmentStore.CalendarEvent] = []
    var selectedDate: Date
    var displayedMonth: Date {
        didSet { calendarDays = Self.buildCalendarDays(for: displayedMonth) }
    }

    private(set) var calendarDays: [Date?]

    @ObservationIgnored private var storeObservation: StoreObservation?
    @ObservationIgnored private let assignmentStore: AssignmentStore
    @ObservationIgnored private let courseStore: CourseStore
    @ObservationIgnored private let now: () -> Date

    private var eventsByDay: [DateComponents: [AssignmentStore.CalendarEvent]] = [:]
    private var assignmentsByEventId: [String: AssignmentStore.Assignment] = [:]

    init(assignments: AssignmentStore = .shared, courses: CourseStore = .shared, now: @escaping () -> Date = AppClock.now) {
        assignmentStore = assignments
        courseStore = courses
        self.now = now
        let today = now()
        selectedDate = today
        displayedMonth = today
        calendarDays = Self.buildCalendarDays(for: today)
    }

    func assignment(for event: AssignmentStore.CalendarEvent) -> AssignmentStore.Assignment? {
        event.source == .moodle ? assignmentsByEventId[event.eventId] : nil
    }

    var eventsForSelectedDate: [AssignmentStore.CalendarEvent] {
        events.filter { $0.date.isSameDay(as: selectedDate) }
            .sorted { $0.date < $1.date }
    }

    func eventsOnDate(_ date: Date) -> [AssignmentStore.CalendarEvent] {
        let key = TaipeiTime.calendar.dateComponents([.year, .month, .day], from: date)
        return eventsByDay[key] ?? []
    }

    func previousMonth() {
        displayedMonth = TaipeiTime.calendar.date(byAdding: .month, value: -1, to: displayedMonth)!
    }

    func nextMonth() {
        displayedMonth = TaipeiTime.calendar.date(byAdding: .month, value: 1, to: displayedMonth)!
    }

    func goToToday() {
        let today = now()
        selectedDate = today
        displayedMonth = today
    }

    static let pagedYears = 1900..<2100
    static let monthPageCount = pagedYears.count * 12

    static func monthPage(of date: Date) -> Int {
        let parts = TaipeiTime.calendar.dateComponents([.year, .month], from: date)
        let page = (parts.year! - pagedYears.lowerBound) * 12 + parts.month! - 1
        return min(max(page, 0), monthPageCount - 1)
    }

    static func month(atPage page: Int) -> Date {
        TaipeiTime.calendar.date(from: DateComponents(year: pagedYears.lowerBound + page / 12, month: page % 12 + 1))!
    }

    func load(moodle: @escaping () -> MoodleCacheContext?) {
        guard storeObservation == nil else { return }

        setEvents(assignmentStore.loadCalendarEvents(), moodle: moodle())

        storeObservation = StoreObservation(read: { [assignmentStore, courseStore] in
            _ = (AppDataRevision.current, assignmentStore.revision, courseStore.revision)
        }) { [weak self] in
            guard let self else { return }
            setEvents(assignmentStore.loadCalendarEvents(), moodle: moodle())
        }
    }

    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    /// The refresh this starts, or the one already running.
    @discardableResult
    func triggerRefresh(authService: AuthService) -> Task<Void, Never> {
        TransientRetry.hurry()
        if let refreshTask { return refreshTask }
        let signIn = authService.session.currentSignIn
        let task = Task {
            await refresh(authService: authService, for: signIn)
            refreshTask = nil
        }
        refreshTask = task
        return task
    }

    func refresh(authService: AuthService, for signIn: SignIn) async {
        guard await SchoolRefresh.begin(for: signIn) else { return }
        SchoolRefresh.dropMoodleCourses()
        async let moodleEvents = SchoolRefresh.moodleEvents(authService: authService, for: signIn)
        async let schoolEvents = SchoolRefresh.schoolEvents(authService: authService, for: signIn)
        let (moodle, school) = await (moodleEvents, schoolEvents)
        defer { SchoolRefresh.end() }
        let updated = moodle + (school ?? events.filter { $0.source == .school })
        guard assignmentStore.saveCalendarEvents(updated, for: signIn) else { return }
        setEvents(updated, moodle: MoodleCacheContext.signedIn(authService, for: signIn))
    }

    static func buildCalendarDays(for month: Date) -> [Date?] {
        let cal = TaipeiTime.calendar
        let start = month.startOfMonth
        let daysInMonth = month.daysInMonth
        let firstWeekday = month.firstWeekdayOfMonth

        var days: [Date?] = Array(repeating: nil, count: firstWeekday - 1)
        for day in 1...daysInMonth {
            var components = cal.dateComponents([.year, .month], from: start)
            components.day = day
            days.append(cal.date(from: components))
        }
        while days.count % 7 != 0 { days.append(nil) }
        return days
    }

    private func openableAssignments(moodle: MoodleCacheContext?) -> [String: AssignmentStore.Assignment] {
        let cachedRecordIds = moodle.map { Set(MoodleCourseAssignments.records(in: $0).map { String($0.assignId) }) } ?? []
        return Dictionary(
            assignmentStore.loadAssignments().ofTimetable(CanonicalCourseProvider(courses: courseStore).currentCourses())
                .filter { MoodleCourseStore.opens($0, cachedRecordIds: cachedRecordIds) }
                .map { ($0.calendarEventId, $0) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private func setEvents(_ newEvents: [AssignmentStore.CalendarEvent], moodle: MoodleCacheContext?) {
        let newEvents = newEvents.filter { $0.source != .holiday && $0.source != .semester }
            + SchoolCalendar.events()
        events = newEvents
        assignmentsByEventId = openableAssignments(moodle: moodle)
        let cal = TaipeiTime.calendar
        eventsByDay = Dictionary(grouping: newEvents) { event in
            cal.dateComponents([.year, .month, .day], from: event.date)
        }
    }
}
