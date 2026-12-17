import SwiftUI
import UIKit

@Observable
final class HomeViewModel {
    private static let assignmentMutationAnimation = Animation.snappy(duration: 0.28, extraBounce: 0)

    private var prefersReducedMotion: Bool { UIAccessibility.isReduceMotionEnabled }

    let layout = HomeLayout()
    var allCourses: [CourseStore.Course] = []
    var todayCourses: [CourseStore.Course] = []
    var assignments = HomeAssignmentList()
    var sheets = HomeSheets()
    var isEditingHome = false

    private var hasLoaded = false
    @ObservationIgnored private var storeObservation: StoreObservation?
    @ObservationIgnored private var layoutObservation: StoreObservation?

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

    private func reloadFromCache() {
        let courses = CanonicalCourseProvider().currentCourses()
        let all = AssignmentStore.shared.loadAssignments()
        TigerDuckTheme.ensureAssignments(courses: courses, for: AccountSession.school.currentSignIn)
        allCourses = courses
        todayCourses = courses.coursesForToday()
        assignments.all = all.ofTimetable(courses)
        assignments.recompute()
    }

    func load(authService: AuthService) {
        guard !hasLoaded else { return }
        hasLoaded = true
        layout.loadSavedLayoutAddingNewSections()
        reloadFromCache()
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

    func markAssignmentAsLocallyCompleted(_ assignment: AssignmentStore.Assignment) {
        withAnimation(markAnimation) { assignments.markCompleted(assignment) }
    }

    func undoLocallyCompleted(_ assignment: AssignmentStore.Assignment) {
        withAnimation(markAnimation) { assignments.undoCompleted(assignment) }
    }

    func setIgnoresCourse(_ ignore: Bool, courseNo: String, for signIn: SignIn) {
        AssignmentStore.shared.apply(.ignoreCourse(courseNo: courseNo, semester: SchoolTerms.current, ignored: ignore), for: signIn)
        withAnimation(markAnimation) { reloadFromCache() }
    }

    private var markAnimation: Animation? {
        prefersReducedMotion ? nil : Self.assignmentMutationAnimation
    }
}
