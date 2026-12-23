import Foundation
import SwiftUI
import Testing
@testable import TigerDuck

struct DueDateScheduleTests {
    private static let minute = Date(timeIntervalSinceReferenceDate: 820_000_020)

    private static func offsets(_ due: [TimeInterval], from start: TimeInterval, count: Int) -> [TimeInterval] {
        DueDateSchedule(dueDates: due.map { minute + $0 }).entries(from: minute + start, mode: .normal)
            .prefix(count).map { ($0.timeIntervalSince(minute) * 100).rounded() / 100 }
    }

    @Test("a schedule turns every minute, and every second of the minute before each due date")
    func secondsBeforeADueDate() {
        #expect(Self.offsets([], from: 5.5, count: 3) == [5.5, 60, 120])
        #expect(Self.offsets([600], from: 0, count: 3) == [0, 60, 120])
        #expect(Self.offsets([90], from: 5.5, count: 5) == [5.5, 30, 31, 32, 33])
        #expect(Self.offsets([90, 30.25], from: 28.5, count: 5) == [28.5, 29.25, 30, 30.25, 31])
        #expect(Self.offsets([60], from: 58.4, count: 4) == [58.4, 59, 60, 120])
        #expect(Self.offsets([30], from: 40, count: 2) == [40, 60])
    }

    @Test("the last minute never repeats an entry")
    func strictlyIncreasing() {
        let due = Self.minute + 90.1
        let entries = Array(DueDateSchedule(dueDates: [due]).entries(from: Self.minute, mode: .normal).prefix(70))
        #expect(zip(entries, entries.dropFirst()).allSatisfy { $1.timeIntervalSince($0) > 0.02 })
        #expect(entries.contains(due))
    }
}
