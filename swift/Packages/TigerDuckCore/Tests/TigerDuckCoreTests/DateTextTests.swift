import Foundation
import Testing
import TigerDuckCore

struct DateTextTests {
    private static let evening = TaipeiTime.calendar.date(
        from: DateComponents(year: 2026, month: 1, day: 2, hour: 20, minute: 3)
    )!

    @Test("dates read with slashes, and times on a 24-hour clock, in Taipei")
    func styles() {
        #expect(Self.evening.formatted(DateText.time) == "20:03")
        #expect(Self.evening.formatted(DateText.day) == "1/2")
        #expect(Self.evening.formatted(DateText.fullDate) == "2026/01/02")
        #expect(Self.evening.formatted(DateText.month) == "2026/01")
    }
}
