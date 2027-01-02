import SwiftUI
import UIKit

@Observable
final class HomeViewModel {
    private var prefersReducedMotion: Bool { UIAccessibility.isReduceMotionEnabled }

    let layout = HomeLayout()
    var allCourses: [CourseStore.Course] = []
    var assignments = HomeAssignmentList()
    var sheets = HomeSheets()
    var isEditingHome = false

    private var hasLoaded = false
    @ObservationIgnored private var storeObservation: StoreObservation?
    @ObservationIgnored private var layoutObservation: StoreObservation?
    @ObservationIgnored private var gradeObservation: StoreObservation?

    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    init() {
        storeObservation = StoreObservation(read: { _ = AppDataRevision.current }) { [weak self] in
            self?.reloadFromCache()
        }
        layoutObservation = StoreObservation(read: { _ = HomeArrangement.shared.box.document }) { [weak self] in
            guard let self, self.hasLoaded else { return }
            self.layout.showSavedLayout()
        }
    }

    func shownSections(timeMachineHasContent: Bool) -> [HomeSection] {
        if isEditingHome || timeMachineHasContent { return layout.sections }
        return layout.sections.filter { $0.type != .todayCourses }
    }

    private func followGrades(authService: AuthService) {
        let load = { [weak self] in
            let signIn = authService.session.currentSignIn
            self?.assignments.grades = MoodleCacheContext.signedIn(authService, for: signIn).map {
                AssignmentGrades.kept(in: $0, news: InboxStore.shared.document.items)
            } ?? AssignmentGrades()
        }
        load()
        gradeObservation = StoreObservation(read: {
            _ = (AssignmentGradeRevision.shared.value, InboxStore.shared.document, AppDataRevision.current, authService.session.currentSignIn)
        }, onChange: load)
    }

    private func reloadFromCache() {
        let courses = CanonicalCourseProvider().currentCourses()
        TigerDuckTheme.ensureAssignments(courses: courses, for: AccountSession.school.currentSignIn)
        allCourses = courses
        assignments.reload(for: courses)
    }

    func load(authService: AuthService) {
        guard !hasLoaded else { return }
        hasLoaded = true
        layout.loadSavedLayout()
        reloadFromCache()
        followGrades(authService: authService)
    }

    func refresh(authService: AuthService) async {
        await fetchData(authService: authService)
    }

    /// The refresh this starts, or the one already running.
    @discardableResult
    func triggerRefresh(authService: AuthService) -> Task<Void, Never> {
        TransientRetry.hurry()
        if let refreshTask { return refreshTask }
        let task = Task { [weak self] in
            await self?.fetchData(authService: authService)
            self?.refreshTask = nil
        }
        refreshTask = task
        return task
    }

    private func fetchData(authService: AuthService) async {
        let signIn = await authService.session.startingSignIn
        guard await SchoolRefresh.begin(for: signIn) else { return }
        SchoolRefresh.dropMoodleCourses()
        await SchoolRefresh.assignments(authService: authService, for: signIn)
        reloadFromCache()
        SchoolRefresh.end()
    }

    func archiveAssignment(_ assignment: AssignmentStore.Assignment) {
        withAnimation(markAnimation) { assignments.archive(assignment) }
    }

    func unarchiveAssignment(_ assignment: AssignmentStore.Assignment) {
        withAnimation(markAnimation) { assignments.unarchive(assignment) }
    }

    func setIgnoresCourse(_ ignore: Bool, courseNo: String, for signIn: SignIn) {
        AssignmentStore.shared.apply(.ignoreCourse(courseNo: courseNo, semester: SchoolTerms.ofClasses, ignored: ignore), for: signIn)
        withAnimation(markAnimation) { reloadFromCache() }
    }

    private var markAnimation: Animation? {
        prefersReducedMotion ? nil : .listChange
    }
}
