import Foundation
import TigerDuckCore

extension Date {
    static let scheduleCalendar: Calendar = TaipeiTime.calendar

    var timeString: String { formatted(DateText.time) }

    /// `1/2`, and `2025/01/02` in another year.
    func shortDateString(now: Date = AppClock.now(), spoken: Bool = false) -> String {
        guard isInYear(of: now) else { return spoken ? spokenDate : fullDateString }
        return spoken ? formatted(Self.spoken.month(.wide).day()) : formatted(DateText.day)
    }

    var fullDateString: String { formatted(DateText.fullDate) }

    /// The time today, else the short date.
    func listDateString(now: Date = AppClock.now(), spoken: Bool = false) -> String {
        isSameDay(as: now) ? timeString : shortDateString(now: now, spoken: spoken)
    }

    func dateTimeString(now: Date = AppClock.now(), spoken: Bool = false) -> String {
        "\(shortDateString(now: now, spoken: spoken)) \(timeString)"
    }

    var fullDateTimeString: String { "\(fullDateString) \(timeString)" }

    var monthString: String { formatted(DateText.month) }

    /// `1/2 (Fri)`, or a single character for the weekday in a language where no two days share it.
    var dayWeekdayString: String {
        var calendar = Self.scheduleCalendar
        calendar.locale = .autoupdatingCurrent
        let letters = calendar.veryShortWeekdaySymbols
        let names = Set(letters).count == letters.count ? letters : calendar.shortWeekdaySymbols
        return "\(formatted(DateText.day)) (\(names[calendar.component(.weekday, from: self) - 1]))"
    }

    /// The day with its weekday, led by today's or tomorrow's name.
    func dayLabel(today: Date = AppClock.now(), spoken: Bool = false) -> String {
        let day = spoken ? spokenDay : dayWeekdayString
        if isSameDay(as: today) { return "\(String(localized: "calendar_today")) \(day)" }
        if let tomorrow = Self.scheduleCalendar.date(byAdding: .day, value: 1, to: today), isSameDay(as: tomorrow) {
            return "\(String(localized: "widget_tomorrow")) \(day)"
        }
        return day
    }

    /// What VoiceOver says for a date, a day or a month, as it reads the slashes out. The dates whose
    /// parts depend on today take `spoken: true` instead.
    var spokenDate: String { formatted(Self.spoken.year().month(.wide).day()) }
    var spokenDateTime: String { "\(spokenDate) \(timeString)" }
    var spokenDay: String { formatted(Self.spoken.weekday(.wide).month(.wide).day()) }
    var spokenMonth: String { formatted(Self.spoken.year().month(.wide)) }

    private static let spoken = Date.FormatStyle(calendar: TaipeiTime.calendar, timeZone: TaipeiTime.timeZone)

    private func isInYear(of other: Date) -> Bool {
        Self.scheduleCalendar.isDate(self, equalTo: other, toGranularity: .year)
    }

    var weekdayIndex: Int { ClassTimeline.weekday(of: self) - 1 }

    var scheduleWeekday: Int { weekdayIndex + 1 }

    var isToday: Bool {
        isSameDay(as: AppClock.now())
    }

    func isSameDay(as other: Date) -> Bool {
        Self.scheduleCalendar.isDate(self, inSameDayAs: other)
    }

    var startOfDay: Date {
        Self.scheduleCalendar.startOfDay(for: self)
    }

    var startOfMonth: Date {
        let components = Self.scheduleCalendar.dateComponents([.year, .month], from: self)
        return Self.scheduleCalendar.date(from: components) ?? self
    }

    var daysInMonth: Int {
        Self.scheduleCalendar.range(of: .day, in: .month, for: self)?.count ?? 30
    }

    var firstWeekdayOfMonth: Int {
        let first = startOfMonth
        return Self.scheduleCalendar.component(.weekday, from: first)
    }

    func greetingText() -> String {
        let hour = Self.scheduleCalendar.component(.hour, from: self)
        switch hour {
        case 5..<12: return String(localized: "greeting_morning")
        case 12..<18: return String(localized: "greeting_afternoon")
        default: return String(localized: "greeting_evening")
        }
    }

    func relativeTimeString(from now: Date) -> String {
        let interval = timeIntervalSince(now)
        if interval <= 0 {
            return String(localized: "assignment_status_overdue")
        }
        let suffix = String(localized: "assignment_time_suffix_later")
        if interval > 3 * 86400 {
            return String(format: String(localized: "assignment_time_days_with_suffix"), Int(interval / 86400), suffix)
        }
        if interval >= 3600 {
            return String(format: String(localized: "assignment_time_hours_with_suffix"), Int(interval / 3600), suffix)
        }
        if interval >= 60 {
            return String(format: String(localized: "assignment_time_minutes_with_suffix"), Int(interval / 60), suffix)
        }
        return String(format: String(localized: "assignment_time_seconds_with_suffix"), max(1, Int(interval)), suffix)
    }
}
