import Foundation
import Observation

/// Each term's courses the student withdrew from in the second round, kept once they leave the term.
/// `CourseStore` holds none of them, so nothing but the class table and a course upload shows one.
@Observable
final class WithdrawnCourseStore {
    static let shared = WithdrawnCourseStore()

    @ObservationIgnored private let files: WithdrawnCourseFiles
    @ObservationIgnored private let courses: CourseStore
    private var revision = 0

    init(folders: CacheFolders = .app, courses: CourseStore = .shared) {
        files = WithdrawnCourseFiles(folders: folders)
        self.courses = courses
    }

    /// The term's, but none it holds again, as one added by hand.
    func load(semester: String) -> [SDCourse] {
        _ = revision
        let held = Set(heldCourses(semester: semester).map(\.courseNo))
        return files.load(semester: semester).filter { !held.contains($0.courseNo) }
    }

    /// `load`, while the class table is set to show such courses.
    func loadShown(semester: String) -> [SDCourse] {
        ScheduleDisplay.shared.isOn(.withdrawnCourses) ? load(semester: semester) : []
    }

    func forget(semester: String, for signIn: SignIn) {
        save([], semester: semester, for: signIn)
    }

    /// Keeps `courseNos` as the term holds them, or else as in `known`, before they leave it.
    func keep(_ courseNos: Set<String>, semester: String, known: [SDCourse] = [], for signIn: SignIn) {
        let kept = files.load(semester: semester)
        let new = courseNos.subtracting(kept.map(\.courseNo))
        guard !new.isEmpty else { return }
        let told = heldCourses(semester: semester) + known
        let added = new.sorted().compactMap { courseNo in told.first { $0.courseNo == courseNo } }
        if !added.isEmpty { save(kept + added, semester: semester, for: signIn) }
    }

    /// Saves details a fetch looked up, on the terms of `CourseStore.saveFetchedCourses`.
    func saveLookedUp(
        _ found: [SDCourse], semester: String, display: CourseStore.Display, since token: EditToken, for signIn: SignIn
    ) {
        guard !found.isEmpty, display == courses.currentDisplay(), !courses.termWasReset(semester, since: token) else { return }
        let new = Set(found.map(\.courseNo))
        let kept = files.load(semester: semester).filter { !new.contains($0.courseNo) }
        save(kept + found, semester: semester, for: signIn)
    }

    private func save(_ courses: [SDCourse], semester: String, for signIn: SignIn) {
        guard signIn.isCurrent else { return }
        files.save(courses, semester: semester)
        revision &+= 1
    }

    private func heldCourses(semester: String) -> [SDCourse] {
        courses.loadCourses(semester: semester) + courses.loadUserAddedCourses(semester: semester)
    }
}
