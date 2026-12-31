import Foundation
import Testing
import TigerDuckCore
@testable import TigerDuck

/// A time of day reads on a 24-hour clock in every locale, as the class times do: a 12-hour
/// locale's hour cycle without its AM or PM showed 20:03 as 08:03
/// (https://github.com/tigerduck-app/tigerduck-app/issues/724).
struct TimeStringTests {
    private static func taipei(_ hour: Int, _ minute: Int) -> Date {
        TaipeiTime.calendar.date(
            from: DateComponents(year: 2026, month: 10, day: 13, hour: hour, minute: minute)
        )!
    }

    @Test("a 12-hour locale reads an evening time on a 24-hour clock")
    func twelveHourLocale() {
        var style = DateText.time
        style.locale = Locale(identifier: "en_US")
        #expect(Self.taipei(20, 3).formatted(style) == "20:03")
        #expect(Self.taipei(0, 5).formatted(style) == "00:05")
    }

    /// Bengali and Marathi write digits of their own, which a time and a Moodle list's stamp keep
    /// out (https://github.com/tigerduck-app/tigerduck-app/pull/757). The device's locale is the
    /// test run's, so `-testLanguage bn -testRegion BD`, or `mr` and `IN`, reads one set to them.
    @Test("a locale with digits of its own still reads 20:03")
    func westernDigits() {
        #expect(Self.taipei(20, 3).timeString == "20:03")
        #expect(Self.taipei(20, 3).listDateString(now: Self.taipei(9, 0)) == "20:03")
    }

    @Test("the time is Taipei's, zero-padded, on a 24-hour clock")
    func taipeiTime() {
        #expect(Self.taipei(20, 3).timeString == "20:03")
        #expect(Self.taipei(8, 10).timeString == "08:10")
        #expect(Self.taipei(0, 5).timeString == "00:05")
    }

    @Test("VoiceOver gets a full date with its year and no slashes")
    func spokenDate() {
        let spoken = Self.taipei(20, 3).spokenDateTime
        #expect(!spoken.contains("/"))
        #expect(spoken.contains(Self.taipei(20, 3).formatted(Date.FormatStyle(timeZone: TaipeiTime.timeZone).year())))
        #expect(spoken.hasSuffix(" 20:03"))
    }

    @Test("a spoken list date is the time today, a day in words this year, and has its year in another")
    func spokenListDates() {
        let evening = Self.taipei(20, 3)
        let (nextDay, nextYear) = (evening + 86_400, evening + 400 * 86_400)
        #expect(evening.listDateString(now: evening, spoken: true) == "20:03")
        #expect(!evening.listDateString(now: nextDay, spoken: true).contains(evening.fullDateString.prefix(4)))
        #expect(!evening.dateTimeString(now: nextDay, spoken: true).contains("/"))
        #expect(evening.listDateString(now: nextYear, spoken: true) == evening.spokenDate)
    }
}
