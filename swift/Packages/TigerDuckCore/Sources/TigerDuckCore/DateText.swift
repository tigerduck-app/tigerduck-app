import Foundation

/// The parts every date and time in the app is written with: slashes, a 24-hour clock and Western
/// digits in every language, in Taipei time.
public enum DateText {
    /// `20:03`
    public static let time = style("\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)")
    /// `1/2`
    public static let day = style("\(month: .defaultDigits)/\(day: .defaultDigits)")
    /// `2026/01/02`
    public static let fullDate = style("\(year: .padded(4))/\(month: .twoDigits)/\(day: .twoDigits)")
    /// `2026/01`
    public static let month = style("\(year: .padded(4))/\(month: .twoDigits)")

    private static func style(_ format: Date.FormatString) -> Date.VerbatimFormatStyle {
        Date.VerbatimFormatStyle(format: format, timeZone: TaipeiTime.timeZone, calendar: TaipeiTime.calendar)
    }
}
