import Foundation

/// The school's calendar and time zone. Day and class-time math runs in Taipei whatever zone the
/// device is set to, so a class is on the same day for a student abroad.
public enum TaipeiTime {
    public static let timeZone: TimeZone = TimeZone(identifier: "Asia/Taipei") ?? .current

    public static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }()

    /// The Taipei date as `yyyy-MM-dd`.
    public static func dayKey(for date: Date) -> String {
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }

    /// The start of the Taipei day a `yyyy-MM-dd` key names.
    public static func day(fromKey key: String) -> Date? {
        let parts = key.split(separator: "-")
        guard parts.count == 3, let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else {
            return nil
        }
        return calendar.date(from: DateComponents(year: year, month: month, day: day))
    }

    /// The minutes since midnight on `calendar`'s clock, Taipei's unless another is given.
    public static func minuteOfDay(_ date: Date, in calendar: Calendar = TaipeiTime.calendar) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}

extension Calendar {
    /// Counting from 1, the seven-day week from `start`'s day that `date` falls in; nil on an earlier day.
    public func week(of date: Date, countingFrom start: Date) -> Int? {
        guard let days = dateComponents([.day], from: startOfDay(for: start), to: startOfDay(for: date)).day,
              days >= 0 else { return nil }
        return days / 7 + 1
    }
}
