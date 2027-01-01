import Foundation

extension Array where Element == SDAssignment {
    func unfinished(for courseNo: String) -> [SDAssignment] {
        filter { $0.courseNo == courseNo && !$0.isCompleted && !$0.isArchived }
            .sortedByDueDate()
    }

    func hasUnfinished(for courseNo: String) -> Bool {
        contains { $0.courseNo == courseNo && !$0.isCompleted && !$0.isArchived }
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
        switch filter {
        case .ignored: return self
        case .all: return partitionedByDueDate({ $0.listedDate ?? $0.publishedAt }, title: \.displayTitle, now: now)
        case .incomplete: break
        }
        let isPinned = { (assignment: SDAssignment) in assignment.listedDate == nil && assignment.status(now: now) == .pending }
        let pinned = self.filter(isPinned).sortedByDueDate(\.listedDate, title: \.displayTitle, by: <)
        let rest = self.filter { !isPinned($0) }
        return pinned + rest.sortedByDueDate(\.listedDate, title: \.displayTitle, by: <)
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
