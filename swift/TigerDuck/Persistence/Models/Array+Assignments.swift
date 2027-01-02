import Foundation

extension Array where Element == SDAssignment {
    func unfinished(for courseNo: String, in term: String) -> [SDAssignment] {
        filter { $0.isUnfinished(for: courseNo, in: term) }
            .sortedByDueDate()
    }

    func hasUnfinished(for courseNo: String, in term: String) -> Bool {
        contains { $0.isUnfinished(for: courseNo, in: term) }
    }

    func upcomingSorted() -> [SDAssignment] {
        filter { !$0.isCompleted && !$0.isArchived }
            .sortedByDueDate()
    }

    func ignoredSorted() -> [SDAssignment] {
        filter { $0.isArchived }
            .sortedByDueDate()
    }

    func hasIgnored() -> Bool {
        contains { $0.isArchived }
    }

    func ofTimetable(_ courses: [SDCourse]) -> [SDAssignment] {
        let courseNos = Set(courses.map(\.courseNo))
        return courseNos.isEmpty ? self : filter { courseNos.contains($0.courseNo) }
    }

    func sortedByDueDate(by areInOrder: (Date, Date) -> Bool = (<)) -> [SDAssignment] {
        sortedByDueDate(\.dueDate, title: \.displayTitle, by: areInOrder)
    }

    func partitionedByDueDate(now: Date) -> [SDAssignment] {
        partitionedByDueDate(\.dueDate, title: \.displayTitle, now: now)
    }

    func homeOrdered(now: Date, filter: AssignmentFilter) -> [SDAssignment] {
        let date = { (assignment: SDAssignment) in assignment.listedDate ?? assignment.publishedAt }
        return switch filter {
        case .incomplete: sortedByDueDate(date, title: \.displayTitle, by: <)
        case .all, .ignored: partitionedByDueDate(date, title: \.displayTitle, now: now)
        }
    }
}

extension Sequence {
    func sortedByDueDate(
        _ dueDate: (Element) -> Date?, title: (Element) -> String, by areInOrder: (Date, Date) -> Bool
    ) -> [Element] {
        sorted { lhs, rhs in
            switch (dueDate(lhs), dueDate(rhs)) {
            case let (lhsDue?, rhsDue?): areInOrder(lhsDue, rhsDue)
            case (.some, nil): true
            case (nil, .some): false
            case (nil, nil): title(lhs).localizedStandardCompare(title(rhs)) == .orderedAscending
            }
        }
    }

    func partitionedByDueDate(_ dueDate: (Element) -> Date?, title: (Element) -> String, now: Date) -> [Element] {
        sortedByDueDate(dueDate, title: title) { lhs, rhs in
            let lhsToCome = lhs >= now
            guard lhsToCome == (rhs >= now) else { return lhsToCome }
            return lhsToCome ? lhs < rhs : lhs > rhs
        }
    }
}

private extension SDAssignment {
    func isUnfinished(for courseNo: String, in term: String) -> Bool {
        self.courseNo == courseNo && (semester ?? SchoolTerms.ofClasses) == term && !isCompleted && !isArchived
    }
}
