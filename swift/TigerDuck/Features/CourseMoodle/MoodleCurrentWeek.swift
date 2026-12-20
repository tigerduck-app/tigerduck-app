import Foundation
import TigerDuckCore

/// Moodle numbers a weekly course's sections from its start date, so those need no dates. Any
/// other format leaves the week to the section names, the only place a teacher writes it.
nonisolated enum MoodleCurrentWeek {
    static let weeklyFormat = "weeks"

    /// The shown section today falls in, dated among every section Moodle listed.
    static func sectionId(
        in materials: MoodleCourseMaterials,
        format: String?,
        startDate: Date?,
        now: Date,
        calendar: Calendar
    ) -> Int? {
        let names = materials.sectionNames
            ?? materials.sections.map { MoodleSectionName(id: $0.id, number: $0.number, name: $0.name) }
        guard let id = current(in: names, format: format, startDate: startDate, now: now, calendar: calendar) else { return nil }
        return materials.sections.contains { $0.id == id } ? id : nil
    }

    static func sectionId(
        in sections: [MoodleMaterialSection],
        format: String?,
        startDate: Date?,
        now: Date,
        calendar: Calendar
    ) -> Int? {
        sectionId(in: MoodleCourseMaterials(sections: sections), format: format, startDate: startDate, now: now, calendar: calendar)
    }

    static func current(
        in sections: [MoodleSectionName],
        format: String?,
        startDate: Date?,
        now: Date,
        calendar: Calendar
    ) -> Int? {
        let today = calendar.startOfDay(for: now)
        let dates = dates(of: sections, format: format, startDate: startDate, reference: today, calendar: calendar)
        return sections.first { dates[$0.id]?.contains(today) == true }?.id
    }

    /// Each dated section's days, the end excluded. Section 0 has none.
    static func dates(
        of sections: [MoodleSectionName],
        format: String?,
        startDate: Date?,
        reference: Date,
        calendar: Calendar
    ) -> [Int: Range<Date>] {
        guard format == weeklyFormat, let startDate else {
            return datesByNames(sections, reference: calendar.startOfDay(for: reference), calendar: calendar)
        }
        let first = calendar.startOfDay(for: startDate)
        var dates: [Int: Range<Date>] = [:]
        for section in sections {
            guard let number = section.number, number > 0,
                  let start = calendar.date(byAdding: .day, value: (number - 1) * 7, to: first),
                  let end = calendar.date(byAdding: .day, value: 7, to: start) else { continue }
            dates[section.id] = start..<end
        }
        return dates
    }

    private struct DatedSection {
        let id: Int
        let start: Date
        let end: Date
    }

    /// A name often gives only its week's first day, so a section lasts at least a week. Dates
    /// that do not rise are likelier other numbers, such as "Quiz 1/2", than a schedule, unless at
    /// least three rise and make up three quarters of them: then the rest, such as a makeup week
    /// listed last, are the exceptions and lose only their own dates.
    private static func datesByNames(_ sections: [MoodleSectionName], reference: Date, calendar: Calendar) -> [Int: Range<Date>] {
        let named = sections.filter { $0.number != 0 }.compactMap { section -> DatedSection? in
            let days = monthDays(in: section.name).compactMap { date($0, near: reference, calendar: calendar) }
            guard let first = days.first, let last = days.last,
                  let week = calendar.date(byAdding: .day, value: 7, to: first),
                  let after = calendar.date(byAdding: .day, value: 1, to: last) else { return nil }
            return DatedSection(id: section.id, start: first, end: max(week, after))
        }
        let dated = longestRise(of: named)
        guard dated.count == named.count || (dated.count >= 3 && dated.count * 4 >= named.count * 3) else { return [:] }
        var dates: [Int: Range<Date>] = [:]
        for (index, section) in dated.enumerated() {
            let next = dated.indices.contains(index + 1) ? dated[index + 1].start : section.end
            dates[section.id] = section.start..<max(section.start, min(section.end, next))
        }
        return dates
    }

    /// The longest run of sections, in listed order, whose starts never fall. Of equal runs, the
    /// one ending first, and within it the earlier listed section, wins.
    private static func longestRise(of sections: [DatedSection]) -> [DatedSection] {
        var length = [Int](repeating: 1, count: sections.count)
        var previous = [Int?](repeating: nil, count: sections.count)
        for index in sections.indices {
            for earlier in 0..<index where sections[earlier].start <= sections[index].start && length[earlier] + 1 > length[index] {
                length[index] = length[earlier] + 1
                previous[index] = earlier
            }
        }
        guard let longest = length.max(), var index = length.firstIndex(of: longest) else { return [] }
        var run = [sections[index]]
        while let earlier = previous[index] {
            run.insert(sections[earlier], at: 0)
            index = earlier
        }
        return run
    }

    private static let monthDay = try! NSRegularExpression(pattern: #"(?<!\d)(\d{1,2})(?:[/／]|\s*月\s*)(\d{1,2})(?!\d)"#)

    private static func monthDays(in name: String) -> [(month: Int, day: Int)] {
        monthDay.matches(in: name, range: NSRange(name.startIndex..., in: name)).compactMap { match in
            guard let month = Range(match.range(at: 1), in: name).flatMap({ Int(name[$0]) }),
                  let day = Range(match.range(at: 2), in: name).flatMap({ Int(name[$0]) }) else { return nil }
            return (month, day)
        }
    }

    /// The date with that month and day nearest today, which puts a December section of a term
    /// across New Year in the year before its January ones.
    private static func date(_ monthDay: (month: Int, day: Int), near today: Date, calendar: Calendar) -> Date? {
        let year = calendar.component(.year, from: today)
        return (year - 1...year + 1)
            .compactMap { calendar.date(from: DateComponents(year: $0, month: monthDay.month, day: monthDay.day)) }
            .filter {
                calendar.component(.month, from: $0) == monthDay.month && calendar.component(.day, from: $0) == monthDay.day
            }
            .min { abs($0.timeIntervalSince(today)) < abs($1.timeIntervalSince(today)) }
    }
}
