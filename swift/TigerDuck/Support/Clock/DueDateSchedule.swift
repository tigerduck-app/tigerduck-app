import SwiftUI

/// Every minute, and every second of the last minute before a due date, whose text then counts
/// seconds (`relativeTimeString`).
nonisolated struct DueDateSchedule: TimelineSchedule {
    let dueDates: [Date]

    func entries(from start: Date, mode: TimelineScheduleMode) -> UnfoldFirstSequence<Date> {
        sequence(first: start) { next(after: $0) }
    }

    func next(after date: Date) -> Date {
        let minute = Date(timeIntervalSinceReferenceDate: ((date.timeIntervalSinceReferenceDate / 60).rounded(.down) + 1) * 60)
        return dueDates.filter { $0 > date }.map { due in
            // A little less than what is left, so a date one second ahead of the last is not it again.
            due.addingTimeInterval(1 - min(61, max(1, (due.timeIntervalSince(date) - 0.01).rounded(.up))))
        }.reduce(minute, min)
    }
}
