import SwiftUI

/// Every minute, and every second of the last minute before a due date, whose text then counts
/// seconds (`relativeTimeString`). The dates are real time, like every timeline's.
nonisolated struct DueDateSchedule: TimelineSchedule {
    let dueDates: [Date]
    private static let roundingError = 0.01

    func entries(from start: Date, mode: TimelineScheduleMode) -> UnfoldFirstSequence<Date> {
        sequence(first: start) { next(after: $0) }
    }

    func next(after date: Date) -> Date {
        let nextMinute = Date(timeIntervalSinceReferenceDate: ((date.timeIntervalSinceReferenceDate / 60).rounded(.down) + 1) * 60)
        return dueDates.filter { $0 > date }.map { due in
            let wholeSecondsLeft = (due.timeIntervalSince(date) - Self.roundingError).rounded(.up)
            return due.addingTimeInterval(1 - min(61, max(1, wholeSecondsLeft)))
        }.reduce(nextMinute, min)
    }
}
