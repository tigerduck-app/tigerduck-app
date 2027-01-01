import Foundation
import Testing
import TigerDuckCore
@testable import TigerDuck

struct EmptyClassroomScheduleTests {
    private static let calendar = TaipeiTime.calendar

    private static func time(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute)) ?? .distantPast
    }

    private static func day(_ month: Int, _ day: Int) -> Date {
        time(month, day, 0)
    }

    private static func opens(at now: Date, on day: Date, period: Int) -> Bool {
        let opening = EmptyClassroomSchedule.opening(at: now, horizon: 13)
        return opening.day == day && opening.period == period
    }

    @Test("during a period it opens on that period, and in a break on the next")
    func periodsAndBreaks() {
        let wednesday = Self.day(10, 14)
        #expect(Self.opens(at: Self.time(10, 14, 10, 30), on: wednesday, period: 2))
        #expect(Self.opens(at: Self.time(10, 14, 10, 5), on: wednesday, period: 2))
        #expect(Self.opens(at: Self.time(10, 14, 10), on: wednesday, period: 2))
        #expect(Self.opens(at: Self.time(10, 14, 7), on: wednesday, period: 0))
        #expect(Self.opens(at: Self.time(10, 14, 21, 30), on: wednesday, period: 13))
    }

    @Test("after period D it opens on the next day's first period")
    func afterTheLastPeriod() {
        #expect(Self.opens(at: Self.time(10, 14, 22), on: Self.day(10, 15), period: 0))
    }

    @Test("from Friday night it skips the weekend to Monday")
    func fridayNight() {
        let monday = Self.day(10, 19)
        #expect(Self.opens(at: Self.time(10, 16, 23), on: monday, period: 0))
        #expect(Self.opens(at: Self.time(10, 17, 10), on: monday, period: 0))
        #expect(Self.opens(at: Self.time(10, 18, 23), on: monday, period: 0))
    }

    @Test("with no weekday in reach it stays on today")
    func noWeekdayAhead() {
        let saturday = Self.day(10, 17)
        let opening = EmptyClassroomSchedule.opening(at: Self.time(10, 17, 10), horizon: 1)
        #expect(opening.day == saturday)
        #expect(opening.period == 2)
        #expect(EmptyClassroomSchedule.nextWeekday(after: saturday, horizon: 1) == nil)
    }

    @Test("the periods that have ended, and the one in progress or next")
    func now() {
        #expect(EmptyClassroomSchedule.endedPeriods(at: Self.time(10, 14, 7)) == 0)
        #expect(EmptyClassroomSchedule.endedPeriods(at: Self.time(10, 14, 10, 5)) == 2)
        #expect(EmptyClassroomSchedule.endedPeriods(at: Self.time(10, 14, 22, 30)) == 14)
        #expect(EmptyClassroomSchedule.upcomingPeriod(at: Self.time(10, 14, 7)) == 0)
        #expect(EmptyClassroomSchedule.upcomingPeriod(at: Self.time(10, 14, 10, 45)) == 2)
        #expect(EmptyClassroomSchedule.upcomingPeriod(at: Self.time(10, 14, 22, 30)) == nil)
    }
}
