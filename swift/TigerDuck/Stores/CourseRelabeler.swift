import Defaults
import Foundation
import TigerDuckCore

@MainActor
final class CourseRelabeler {
    private var relabelTask: Task<Void, Never>?

    func relabelAll(for signIn: SignIn) {
        relabelTask?.cancel()
        relabelTask = Task.detached(priority: .userInitiated) {
            let courseAbbrEnabled = Defaults[.useEnglishCourseAbbreviation]
            let classroomAbbrEnabled = Defaults[.useEnglishClassroomAbbreviation]
            let classroomMandarinDisplay = Defaults[.classroomMandarinDisplay]
            let relabel: @MainActor @Sendable ([SDCourse]) -> Bool = { courses in
                NameAbbrService.shared.relabelInPlace(
                    courses,
                    courseAbbrEnabled: courseAbbrEnabled,
                    classroomAbbrEnabled: classroomAbbrEnabled,
                    classroomMandarinDisplay: classroomMandarinDisplay
                ) && !Task.isCancelled
            }

            let relabelTerm: @MainActor @Sendable (String) -> Bool = { semesterCode in
                let withdrawn = WithdrawnCourseStore.shared.load(semester: semesterCode)
                if relabel(withdrawn) {
                    WithdrawnCourseStore.shared.saveLookedUp(
                        withdrawn, semester: semesterCode, display: CourseStore.shared.currentDisplay(),
                        since: CourseStore.shared.editToken, for: signIn
                    )
                }
                let courses = CourseStore.shared.loadCourses(semester: semesterCode)
                if relabel(courses) {
                    CourseStore.shared.saveCourses(courses, semester: semesterCode, for: signIn)
                }
                return courses.isEmpty
            }

            for term in SchoolTerms.inUse.dropFirst() { _ = await relabelTerm(term) }
            var code = SchoolTerms.byDate
            var consecutiveEmpty = 0
            for _ in 0..<AppConstants.cachedSemesterRelabelDepth {
                if Task.isCancelled { return }
                if await relabelTerm(code) {
                    consecutiveEmpty += 1
                    if consecutiveEmpty >= 2 { break }
                } else {
                    consecutiveEmpty = 0
                }
                code = AcademicTerm.previousRegularCode(code)
            }

            if Task.isCancelled { return }
            await MainActor.run {
                let userAdded = CourseStore.shared.loadUserAddedCourses()
                if relabel(userAdded) {
                    CourseStore.shared.saveUserAddedCourses(userAdded, for: signIn)
                }
            }
        }
    }
}
