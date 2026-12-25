import Defaults
import Foundation
import TigerDuckCore

@MainActor
@Observable
final class ClassTableViewModel {
    private(set) var currentSemester: String = SchoolTerms.selected(storedPick: Defaults[.classTableSelectedSemester]) {
        didSet {
            guard currentSemester != oldValue else { return }
            reloadFromCache()
        }
    }

    /// The user's own table keeps the term picked on it; someone else's shown table does not.
    func pickSemester(_ semester: String, for signIn: SignIn) {
        if shownPerson == nil { SchoolAccountKeys.pickSemester(semester, for: signIn) }
        guard semester != currentSemester else { return }
        currentSemester = semester
    }

    var assignments: [AssignmentStore.Assignment] = []
    var selection = ClassTableSelection()
    let grid: ClassTableGrid
    let today: ClassTableToday
    let people: ShownPersonModel
    let editor: ClassTableEditor
    let loader = ClassTableLoader()
    private var terms = OwnTerms(
        options: ClassTableViewModel.semesterOptions(
            including: SchoolTerms.selected(storedPick: Defaults[.classTableSelectedSemester])
        )
    )
    @ObservationIgnored private var storeObservations: [StoreObservation] = []

    private struct OwnTerms {
        var options: [String]
    }

    init(
        isClassDay: @escaping (Date) -> Bool = { _ in true },
        courses: CourseStore = .shared, withdrawn: WithdrawnCourseStore = .shared,
        importedTables: ImportedClassTableStore = .shared,
        clubs: ClubActivities = .shared,
        lookUpImportedTerm: @escaping ShownPersonModel.TermLookup = {
            await SchoolRefresh.importedTerm(semester: $0, courseNos: $1, current: $2)
        }
    ) {
        today = ClassTableToday(isClassDay: isClassDay)
        people = ShownPersonModel(store: importedTables, lookUpTerm: lookUpImportedTerm)
        editor = ClassTableEditor(store: courses, withdrawn: withdrawn)
        grid = ClassTableGrid(clubFeed: clubs)
        editor.owner = self
        loader.owner = self
        grid.onCoursesChange = { [weak self] in self?.refreshCourseColors() }
        storeObservations = [
            StoreObservation(read: { _ = (AppDataRevision.current, withdrawn.loadShown(semester: "")) }) { [weak self] in
                self?.reloadFromCache()
            },
            // An empty list of days still reads the feed, the subscriptions and the club names.
            StoreObservation(read: { _ = (clubs.occurrences(on: []), importedTables.people.map(\.penPal?.clubs)) }) { [weak self] in
                self?.refreshClubs()
            },
        ]
    }

    var courseStore: CourseStore { editor.store }

    var courses: [CourseStore.Course] {
        get { grid.courses }
        set { grid.courses = newValue }
    }

    var shownPerson: ImportedPerson? { people.shownPerson }
    var shownTable: ImportedClassTableStore.ShownTable { people.store.shownTable }
    var availableSemesters: [String] { shownPerson?.semesters ?? terms.options }

    /// Keeps the persisted selection selectable even after it ages out of the
    /// catalogue window — a `Picker` whose tag matches no option renders blank.
    static func semesterOptions(including selected: String) -> [String] {
        let options = SchoolTerms.available()
        return options.contains(selected) ? options : (options + [selected]).sorted { AcademicTerm.precedes($1, $0) }
    }

    func refreshSemesterOptions() {
        guard shownPerson == nil else { return }
        terms.options = Self.semesterOptions(including: currentSemester)
    }

    /// A pick of the term now in session is dropped, so the table moves on when that term ends.
    @discardableResult
    func followCurrentSemesterIfUnpicked() -> Bool {
        if let confirmed = SchoolTerms.confirmedCurrent, Defaults[.classTableSelectedSemester] == confirmed {
            SchoolAccountKeys.pickSemester(confirmed, for: AccountSession.school.currentSignIn)
        }
        let current = SchoolTerms.current
        guard shownPerson == nil, Defaults[.classTableSelectedSemester] == nil, current != currentSemester else { return false }
        follow(current)
        return true
    }

    private func follow(_ semester: String) {
        currentSemester = semester
    }

    func displayLabel(for code: String) -> String {
        AcademicTerm.label(of: code)
    }

    func ownCourses(in semester: String) -> [CourseStore.Course] {
        var merged = courseStore.loadCourses(semester: semester)
        for course in courseStore.loadUserAddedCourses(semester: semester) where !merged.contains(where: { $0.courseNo == course.courseNo }) {
            merged.append(course)
        }
        editor.applyCustomizations(&merged)
        return merged
    }

    func showOwnCourses() {
        grid.show(ownCourses(in: currentSemester), withdrawn: editor.withdrawnCourses(in: currentSemester))
    }

    func reloadFromCache() {
        defer { refreshClubs() }
        guard !followCurrentSemesterIfUnpicked() else { return }
        if let shownPerson {
            today.reload()
            grid.show(shownPerson.courses(in: currentSemester))
            grid.courseChanges = SchoolCalendar.changes
            PenPalRefresh.shared.courses.lookUp(shownPerson.id, in: currentSemester, for: AccountSession.school.currentSignIn)
            return
        }
        terms.options = Self.semesterOptions(including: currentSemester)
        editor.reloadMarks()
        TigerDuckTheme.reload()
        today.reload()
        showOwnCourses()
        assignments = AssignmentStore.shared.loadAssignments()
        grid.courseChanges = SchoolCalendar.changes
    }

    func showShownTable() {
        let shown = shownPerson?.id
        people.showStoredPerson()
        if shownPerson?.id != shown { selection = ClassTableSelection() }
        if shownPerson != nil { editor.closeDialogs() }
        let semester = shownPerson?.semester(keeping: currentSemester)
            ?? SchoolTerms.selected(storedPick: Defaults[.classTableSelectedSemester])
        guard semester != currentSemester else {
            reloadFromCache()
            return
        }
        follow(semester)
    }

    var showsClubs: Bool {
        #if os(iOS)
        shownPerson == nil && currentSemester == SchoolTerms.current
        #else
        false
        #endif
    }

    var hasGrid: Bool { !grid.isEmpty }

    func refreshClubs(now: Date = AppClock.now()) {
        let shared = shownPerson.map { $0.sharedClubs(in: currentSemester) }
        grid.showClubs(on: showsClubs || shared?.isEmpty == false ? (1...7).map { Self.nextDate(onWeekday: $0, from: now) } : [], of: shared)
    }

    func selectClubs(_ overlapping: [ClubOccurrence]) {
        if overlapping.count > 1 {
            selection.clubPicker = .init(clubs: overlapping)
        } else {
            selection.club = overlapping.first
        }
    }

    func pickFromClubPicker(_ club: ClubOccurrence) {
        selection.clubPicker = nil
        selection.club = club
    }

    func refreshShownPerson(for signIn: SignIn, after read: @escaping @MainActor () async -> Void = {}) async {
        if await people.refresh(semester: currentSemester, for: signIn, after: read) == .lookedUpWhileShown { reloadFromCache() }
    }

    func refreshCourseColors() {
        let shown = shownPerson == nil ? courses : []
        TigerDuckTheme.ensureAssignments(courses: shown + today.courses, for: AccountSession.school.currentSignIn)
    }

    var todayCourses: [CourseStore.Course] {
        shownPerson == nil ? today.todayCourses : []
    }

    var ongoingCourses: [OngoingCourseInfo] {
        today.ongoingCourses(changes: grid.courseChanges)
    }

    func hasAssignment(for courseNo: String) -> Bool {
        shownPerson == nil ? assignments.hasUnfinished(for: courseNo) : people.hasAssignment(courseNo: courseNo, semester: currentSemester)
    }

    func assignmentsFor(courseNo: String) -> [AssignmentStore.Assignment] {
        shownPerson == nil ? assignments.unfinished(for: courseNo) : people.assignments(courseNo: courseNo, semester: currentSemester)
    }

    func presentConflictPicker(courseA: CourseStore.Course, courseB: CourseStore.Course, weekday: Int, periodId: String) {
        selection.conflictPickerTarget = .init(courses: [courseA, courseB], weekday: weekday, periodId: periodId)
    }

    func pickFromConflict(_ course: CourseStore.Course) {
        guard let target = selection.conflictPickerTarget else { return }
        selection.conflictPickerTarget = nil
        selectCourse(course, weekday: target.weekday, periodId: target.periodId)
    }

    func selectOngoing(_ info: OngoingCourseInfo) {
        selection.select(ongoing: info, now: AppClock.now())
    }

    func selectCourse(_ course: CourseStore.Course, weekday: Int, periodId: String) {
        selection.weekday = weekday
        selection.periodId = periodId
        selection.coursePeriods = course.block(weekday: weekday, at: periodId, in: onScreenPeriodIds)
        selection.date = showsThisWeek && !course.isWithdrawn ? Self.nextDate(onWeekday: weekday, from: AppClock.now()) : nil
        selection.currentClassSlot = nil
        selection.course = course
    }

    private var onScreenPeriodIds: [String] { grid.activePeriods(withClubs: true).map(\.id) }

    var showsThisWeek: Bool {
        grid.courseChanges.hasAnswered && currentSemester == SchoolTerms.current
    }

    func week(on day: Date, termWeek: (String, Date) -> Int? = SchoolCalendar.week) -> Int? {
        showsThisWeek ? termWeek(currentSemester, day) : nil
    }

    static func nextDate(onWeekday weekday: Int, from today: Date) -> Date {
        let calendar = TaipeiTime.calendar
        let start = calendar.startOfDay(for: today)
        let ahead = (weekday - today.scheduleWeekday + 7) % 7
        return calendar.date(byAdding: .day, value: ahead, to: start) ?? start
    }

    func changedMeeting(of course: CourseStore.Course, weekday: Int, at periodId: String, today: Date) -> CourseTimeSlot? {
        guard showsThisWeek, !course.isWithdrawn else { return nil }
        let date = Self.nextDate(onWeekday: weekday, from: today)
        let changes = grid.courseChanges
        guard !changes.changes(courseNo: course.courseNo, on: date).isEmpty,
              let block = course.block(weekday: weekday, at: periodId, in: onScreenPeriodIds)
        else { return nil }
        return CourseTimeSlot.meeting(of: course, periods: block, on: date, changes: changes)
            .flatMap { $0.changes.isEmpty ? nil : $0 }
    }
}

extension SchoolCalendar.Changes {
    var hasAnswered: Bool { !term.isEmpty }
}
