import Foundation
import Observation

struct AssignmentGrades: Equatable {
    private(set) var reported: [Int: MoodleGradeItem] = [:]
    private(set) var announced: Set<Int> = []

    init() {}

    init(reports: [(grades: MoodleCourseGrades, fetchedAt: Date)], news: [InboxItem]) {
        var withoutGrade: [Int: Date] = [:]
        for report in reports {
            for item in report.grades.items where item.isAssignmentGrade {
                guard let cmId = item.cmid else { continue }
                if item.isShown { reported[cmId] = item } else { withoutGrade[cmId] = report.fetchedAt }
            }
        }
        for item in news {
            guard case .graded(_, let cmId) = item.content, item.date >= withoutGrade[cmId] ?? .distantPast else { continue }
            announced.insert(cmId)
        }
    }

    func isGraded(_ assignment: SDAssignment) -> Bool {
        assignment.moodleCmId.map { reported[$0] != nil || announced.contains($0) } ?? false
    }

    func grade(of assignment: SDAssignment) -> MoodleGradeItem? {
        assignment.moodleCmId.flatMap { reported[$0] }
    }
}

extension AssignmentGrades {
    static func kept(
        in context: MoodleCacheContext, news: [InboxItem], semester: String = CourseSelectionService.currentSemesterCode()
    ) -> AssignmentGrades {
        let courses = CourseLookup.moodleCourseIds(semester: semester, in: context.cache.loadMoodleCourseIdMap())
        let reports = courses.compactMap { courseId in
            context.cache.loadMoodleData(
                MoodleCourseGrades.self, name: MoodleCourseGrades.cacheName(courseId: courseId), account: context.account
            ).map { (grades: $0.value, fetchedAt: $0.fetchedAt) }
        }
        return AssignmentGrades(reports: reports, news: news)
    }
}

@Observable
final class AssignmentGradeRevision {
    static let shared = AssignmentGradeRevision()

    private(set) var value = 0

    func gradesChanged() { value &+= 1 }
}
