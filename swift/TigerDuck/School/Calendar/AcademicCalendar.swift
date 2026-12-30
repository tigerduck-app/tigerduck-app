import Defaults
import Foundation
import os
import TigerDuckCore

nonisolated struct SemesterTerm: Codable, Equatable, Sendable {
    let code: String
    let start: Date
    let end: Date

    var days: QuietDayCalendar.Span { QuietDayCalendar.Span(start: start, end: end) }

    func contains(_ day: Date) -> Bool {
        days.contains(day)
    }
}

nonisolated struct Holiday: Codable, Equatable, Sendable, Identifiable {
    let id: Int
    let nameZh: String
    let nameEn: String
    let start: Date
    let end: Date

    func contains(_ day: Date) -> Bool {
        QuietDayCalendar.Span(start: start, end: end).contains(day)
    }

    func name(for locale: Locale = .current) -> String {
        (locale.identifier.hasPrefix("zh") || locale.language.languageCode?.identifier == "zh")
            ? nameZh
            : nameEn
    }
}

nonisolated struct LastDecoded<Value: Sendable>: Sendable {
    private let last = OSAllocatedUnfairLock<(data: Data, value: Value)?>(initialState: nil)

    func value(of data: Data, decode: @Sendable (Data) -> Value) -> Value {
        last.withLock { last in
            if let last, last.data == data { return last.value }
            let value = decode(data)
            last = (data, value)
            return value
        }
    }
}

nonisolated struct AcademicCalendar: Codable, Equatable, Sendable {
    let revision: Int
    let terms: [SemesterTerm]
    let holidays: [Holiday]

    static let empty = AcademicCalendar(revision: 0, terms: [], holidays: [])

    @TaskLocal static var cachedForTesting: AcademicCalendar?

    static var cached: AcademicCalendar {
        if let cachedForTesting { return cachedForTesting }
        let data = Defaults[.academicCalendarCache]
        guard !data.isEmpty else { return .empty }
        return lastDecoded.value(of: data) { (try? JSONDecoder().decode(AcademicCalendar.self, from: $0)) ?? .empty }
    }

    private static let lastDecoded = LastDecoded<AcademicCalendar>()

    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TaipeiTime.timeZone
        return c
    }()

    static func startOfDay(_ date: Date) -> Date { calendar.startOfDay(for: date) }

    func currentTerm(on day: Date = Date()) -> SemesterTerm? {
        guard !terms.isEmpty else { return nil }
        let d = Self.startOfDay(day)
        let begun = terms.filter { $0.start <= d }
        return begun.max(by: { $0.start < $1.start })
            ?? terms.min(by: { $0.start < $1.start })
    }

    /// With `semester`, only the days of that term are in session, for a class table of one term. A
    /// term the school has not published leaves every term's days in session.
    func quietDays(optedIn: Set<Int>, semester: String? = nil) -> QuietDayCalendar {
        let held = terms.filter { $0.code == semester }
        return QuietDayCalendar(
            terms: (held.isEmpty ? terms : held).map(\.days),
            holidays: holidays.map { QuietDayCalendar.Holiday(id: $0.id, span: .init(start: $0.start, end: $0.end)) },
            optedIn: optedIn
        )
    }

    func isInSession(on day: Date = Date()) -> Bool {
        quietDays(optedIn: []).isInSession(day)
    }

    func holidays(on day: Date) -> [Holiday] {
        holidays.filter { $0.contains(day) }
    }

    func suppressesClasses(on day: Date, optedIn: Set<Int>) -> Bool {
        quietDays(optedIn: optedIn).suppressesClasses(on: day)
    }

    func isClassDay(_ day: Date, optedIn: Set<Int>) -> Bool {
        quietDays(optedIn: optedIn).isClassDay(day)
    }

    /// The week of term `code` that `day` falls in, week 1 being the Monday-to-Sunday week of the
    /// term's first day; nil when `day` is outside that term.
    func week(of code: String, on day: Date) -> Int? {
        terms.first { $0.code == code }?.days.week(on: day)
    }
}

nonisolated struct AcademicCalendarDTO: Decodable, Sendable {
    struct Semester: Decodable, Sendable {
        let code: String
        let start: String
        let end: String
    }

    struct HolidayRow: Decodable, Sendable {
        let id: Int
        let name_zh: String?
        let name_en: String?
        let start: String
        let end: String
    }

    let revision: Int
    let semesters: [Semester]?
    let holidays: [HolidayRow]?
}

nonisolated extension AcademicCalendar {
    init(dto: AcademicCalendarDTO) {
        let terms: [SemesterTerm] = (dto.semesters ?? []).compactMap { row in
            guard !row.code.isEmpty,
                  let start = TaipeiTime.day(fromKey: row.start),
                  let end = TaipeiTime.day(fromKey: row.end),
                  end >= start
            else { return nil }
            return SemesterTerm(code: row.code, start: start, end: end)
        }
        let holidays: [Holiday] = (dto.holidays ?? []).compactMap { row in
            guard let start = TaipeiTime.day(fromKey: row.start),
                  let end = TaipeiTime.day(fromKey: row.end),
                  end >= start
            else { return nil }
            let zh = row.name_zh?.isEmpty == false ? row.name_zh : nil
            let en = row.name_en?.isEmpty == false ? row.name_en : nil
            guard zh != nil || en != nil else { return nil }
            return Holiday(
                id: row.id,
                nameZh: zh ?? en!,
                nameEn: en ?? zh!,
                start: start,
                end: end
            )
        }
        self.init(revision: dto.revision, terms: terms, holidays: holidays)
    }
}
