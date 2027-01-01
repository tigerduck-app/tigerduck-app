import Foundation
import Observation

struct AssignmentGrades: Equatable {
    private(set) var reported: [Int: MoodleGradeItem] = [:]
    private(set) var announced: Set<Int> = []

    init() {}

    init(reports: [Int: (grades: MoodleCourseGrades, fetchedAt: Date)], news: [InboxItem]) {
        for item in reports.values.flatMap(\.grades.items) where item.isAssignmentGrade && item.isShown {
            if let cmId = item.cmid { reported[cmId] = item }
        }
        let readable = reports.filter { !$0.value.grades.items.isEmpty }
        for item in news {
            guard case .graded(_, let cmId) = item.content,
                  item.date >= item.course.flatMap({ readable[$0.moodleId]?.fetchedAt }) ?? .distantPast else { continue }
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
        var reports: [Int: (grades: MoodleCourseGrades, fetchedAt: Date)] = [:]
        for courseId in courses {
            reports[courseId] = context.cache.loadMoodleData(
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
