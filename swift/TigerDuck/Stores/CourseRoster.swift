import Foundation

struct CourseRoster: Equatable {
    let instructor: String
    let enrolledCount: Int
    let maxCount: Int
    let classroom: String
    let schedule: [Int: [String]]

    static func find(courseNo: String, term: String, in store: CourseStore = .shared) -> CourseRoster? {
        let course = store.loadCourses(semester: term).first { $0.courseNo == courseNo }
            ?? store.loadUserAddedCourses().first {
                $0.courseNo == courseNo && ($0.semester == term || $0.semester.isEmpty)
            }
        return course.map(CourseRoster.init)
    }

    /// The letters the school's course pages write a weekday with, as in `T3` or `R10`.
    private static let dayCodes = [1: "M", 2: "T", 3: "W", 4: "R", 5: "F", 6: "S", 7: "U"]

    var scheduleCode: String {
        let order = AppConstants.Periods.chronologicalOrder
        return schedule.sorted { $0.key < $1.key }.flatMap { weekday, periods -> [String] in
            guard let dayCode = Self.dayCodes[weekday] else { return [] }
            return periods
                .sorted { (order.firstIndex(of: $0) ?? Int.max) < (order.firstIndex(of: $1) ?? Int.max) }
                .map { dayCode + $0 }
        }
        .joined(separator: ", ")
    }
}

extension CourseRoster {
    /// A course of the class table, one the user added or one withdrawn from.
    static func held(
        _ courseNo: String, semester: String, in courses: CourseStore = .shared, withdrawn: WithdrawnCourseStore = .shared
    ) -> CourseStore.Course? {
        courses.loadCourses(semester: semester).first { $0.courseNo == courseNo }
            ?? courses.loadUserAddedCourses(semester: semester).first { $0.courseNo == courseNo }
            ?? withdrawn.load(semester: semester).first { $0.courseNo == courseNo }
    }

    init(_ course: SDCourse) {
        self.init(
            instructor: course.instructor, enrolledCount: course.enrolledCount, maxCount: course.maxCount,
            classroom: SDCourse.dedup(course.classroom), schedule: course.schedule
        )
    }
}
