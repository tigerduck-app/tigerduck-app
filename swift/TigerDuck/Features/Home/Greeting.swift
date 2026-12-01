import Foundation
import TigerDuckCore

/// The greeting Home shows: a portal rule that matches now, drawn by weight and kept for the day
/// while the same rules match, else the built-in one. The portal's preview draws the same way
/// (tigerduck-backend `portal/web/src/pages/home/greeting.ts`), and `GreetingVectors.json` in the
/// tests holds its answers.
nonisolated enum Greeting {
    enum Language: Equatable { case zh, en }

    /// A Taipei day as `yyyy-MM-dd` and the minute of that day.
    struct Moment: Equatable {
        let day: String
        let minute: Int

        init(day: String, minute: Int) {
            self.day = day
            self.minute = minute
        }

        init(_ date: Date) {
            let time = TaipeiTime.calendar.dateComponents([.hour, .minute], from: date)
            self.init(day: TaipeiTime.dayKey(for: date), minute: (time.hour ?? 0) * 60 + (time.minute ?? 0))
        }
    }

    /// A copy not fetched for this long is no longer shown.
    static let staleAfter: TimeInterval = 7 * 24 * 3600

    /// The text of the drawn rule, or nil for the built-in greeting.
    static func text(at now: Date, home: AppHomeCopy?, device: String, language: Language?) -> String? {
        guard let language, let home, now.timeIntervalSince(home.fetchedAt) < staleAfter,
              let rule = draw(home.answer.greetings, at: Moment(now), device: device) else { return nil }
        return language == .zh ? rule.textZh : rule.textEn
    }

    /// Chinese and Cantonese show a rule's Chinese text, English its English text; any other
    /// language keeps the built-in greeting.
    static func language(ofTag tag: String) -> Language? {
        switch Locale(identifier: tag).language.languageCode?.identifier {
        case "zh", "yue": .zh
        case "en": .en
        default: nil
        }
    }

    static func draw(_ rules: [GreetingRule], at moment: Moment, device: String) -> GreetingRule? {
        let found = rules.filter { matches($0, at: moment) }
        let total = found.reduce(0) { $0 + $1.weight }
        guard total > 0, let day = found.compactMap({ windowDay($0, at: moment) }).min() else { return nil }
        let ids = found.map(\.id).sorted().map(String.init).joined(separator: ",")
        var roll = Int(fnv1a("\(device)|\(day)|\(ids)") % UInt32(total))
        for rule in found {
            roll -= rule.weight
            if roll < 0 { return rule }
        }
        return nil
    }

    static func matches(_ rule: GreetingRule, at moment: Moment) -> Bool {
        guard let day = windowDay(rule, at: moment) else { return false }
        if !rule.weekdays.isEmpty, !rule.weekdays.contains(isoWeekday(of: day)) { return false }
        if let from = rule.dateFrom, day < from { return false }
        if let to = rule.dateTo, day > to { return false }
        return true
    }

    /// The day the rule's window began, whose weekday and dates it is checked on; nil when the
    /// moment is outside the window.
    static func windowDay(_ rule: GreetingRule, at moment: Moment) -> String? {
        let start = minutes(rule.start), end = minutes(rule.end), now = moment.minute
        if start == end { return moment.day }
        if start < end { return now >= start && now < end ? moment.day : nil }
        if now >= start { return moment.day }
        return now < end ? day(moment.day, plus: -1) : nil
    }

    private static func minutes(_ hhmm: String) -> Int {
        let parts = hhmm.split(separator: ":").compactMap { Int($0) }
        return parts.count == 2 ? parts[0] * 60 + parts[1] : 0
    }

    private static func date(of day: String) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return TaipeiTime.calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    private static func day(_ day: String, plus days: Int) -> String {
        guard let date = date(of: day), let moved = TaipeiTime.calendar.date(byAdding: .day, value: days, to: date) else {
            return day
        }
        return TaipeiTime.dayKey(for: moved)
    }

    private static func isoWeekday(of day: String) -> Int {
        guard let date = date(of: day) else { return 0 }
        let weekday = TaipeiTime.calendar.component(.weekday, from: date)
        return weekday == 1 ? 7 : weekday - 1
    }

    /// FNV-1a over UTF-16 units, as the portal's `hash` reads a string.
    static func fnv1a(_ text: String) -> UInt32 {
        var hash: UInt32 = 0x811C_9DC5
        for scalar in text.unicodeScalars {
            hash = (hash ^ UInt32(scalar.utf16.first ?? 0)) &* 0x0100_0193
        }
        return hash
    }
}
