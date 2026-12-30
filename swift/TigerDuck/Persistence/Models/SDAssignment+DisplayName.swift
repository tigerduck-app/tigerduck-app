import Foundation

extension SDAssignment {
    func displayCourseName(matching course: SDCourse?) -> String {
        let raw: String
        if let course, course.courseNo == courseNo {
            raw = course.displayName
        } else {
            let overrides = CourseStore.shared.loadCourseCustomNamesFlat()
            raw = overrides[courseNo] ?? courseName
        }
        return raw.decodingHTMLEntities()
    }

    var displayTitle: String { title.decodingHTMLEntities() }

    func dueLabel(now: Date) -> String {
        guard let dueDate else { return "—" }
        return dueDate < now ? dueDate.dateTimeString(now: now) : dueDate.relativeTimeString(from: now)
    }

    /// The date Home shows and sorts an assignment by: a submission's time stands in for a missing
    /// due date.
    var listedDate: Date? { dueDate ?? (isCompleted ? submittedAt : nil) }

    func listedTimeLines(now: Date) -> [String] {
        guard let date = listedDate else { return [] }
        return date > now ? [date.relativeTimeString(from: now), date.dateTimeString(now: now)] : [date.dateTimeString(now: now)]
    }
}
