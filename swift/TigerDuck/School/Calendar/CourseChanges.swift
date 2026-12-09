import Defaults
import Foundation
import Observation
import TigerDuckCore

nonisolated struct CourseChange: Equatable, Sendable {
    enum Kind: String, Sendable {
        case cancelled, room, start, end, note, assessment, online
    }

    enum Periods: Equatable, Sendable {
        case everyPeriodThatDay
        case only([String])
    }

    let id: Int
    let courseNo: String
    let kind: Kind
    let periods: Periods
    let room: String?
    let startHHmm: String?
    let endHHmm: String?
    let noteZh: String?
    let noteEn: String?

    func covers(_ period: String) -> Bool {
        switch periods {
        case .everyPeriodThatDay: true
        case .only(let periods): periods.contains(period)
        }
    }

    func note(for locale: Locale = .current) -> String? {
        locale.language.languageCode?.identifier == "zh" ? noteZh : noteEn
    }

    var changedRoom: String? {
        switch kind {
        case .room: room
        case .online: String(localized: "course_change_online")
        default: nil
        }
    }

    var listedText: String? {
        let detail = note().flatMap { $0.isEmpty ? nil : $0 }
        return switch kind {
        case .assessment: detail.map { "\(String(localized: "course_change_assessment")) · \($0)" }
        case .online: [changedRoom, detail].compactMap { $0 }.joined(separator: " · ")
        default: detail
        }
    }
}

nonisolated struct CourseChanges: Equatable, Sendable {
    private struct Key: Hashable {
        let courseNo: String
        let day: Date
    }

    let term: String
    private let byCourseDay: [Key: [CourseChange]]

    static let empty = CourseChanges(term: "", byCourseDay: [:])

    func changes(courseNo: String, on day: Date) -> [CourseChange] {
        byCourseDay[Key(courseNo: courseNo, day: AcademicCalendar.startOfDay(day))] ?? []
    }

    func days(courseNo: String) -> [Date] {
        byCourseDay.keys.filter { $0.courseNo == courseNo }.map(\.day).sorted()
    }

    func isCancelled(courseNo: String, on day: Date, period: String) -> Bool {
        changes(courseNo: courseNo, on: day).contains { $0.kind == .cancelled && $0.covers(period) }
    }

    static var cached: CourseChanges {
        let data = Defaults[.courseChanges]
        guard !data.isEmpty else { return .empty }
        return lastDecoded.value(of: data) { (try? CourseChanges(json: $0)) ?? .empty }
    }

    private static let lastDecoded = LastDecoded<CourseChanges>()
}

nonisolated struct CourseChangesDTO: Codable, Sendable {
    struct Row: Codable, Sendable {
        let id: Int
        let course_no: String
        let kind: String
        let periods: [String]?
        let class_days: [String]?
        let room: String?
        let start: String?
        let end: String?
        let note_zh: String?
        let note_en: String?
    }

    let term: String
    let changes: [Row]
}

nonisolated extension CourseChanges {
    init(json: Data) throws {
        let dto = try JSONDecoder().decode(CourseChangesDTO.self, from: json)
        var index: [Key: [CourseChange]] = [:]
        // Newest first, so of two rows of a kind the newest wins, as the backend's class pushes do:
        // https://github.com/tigerduck-app/tigerduck-backend/blob/dev/server/academic_calendar/changes.py
        for row in dto.changes.sorted(by: { $0.id > $1.id }) {
            guard let change = CourseChange(row: row) else { continue }
            for day in (row.class_days ?? []).compactMap(TaipeiTime.day(fromKey:)) {
                index[Key(courseNo: change.courseNo, day: day), default: []].append(change)
            }
        }
        self.init(term: dto.term, byCourseDay: index)
    }
}

private nonisolated extension CourseChange {
    init?(row: CourseChangesDTO.Row) {
        guard let kind = Kind(rawValue: row.kind) else { return nil }
        let value: String? = switch kind {
        case .cancelled, .online: nil
        case .room: row.room
        case .start: row.start
        case .end: row.end
        case .note, .assessment: row.note_zh
        }
        guard kind == .cancelled || kind == .online || value?.isEmpty == false else { return nil }
        self.init(
            id: row.id,
            courseNo: row.course_no,
            kind: kind,
            periods: row.periods.map(Periods.only) ?? .everyPeriodThatDay,
            room: row.room,
            startHHmm: row.start,
            endHHmm: row.end,
            noteZh: row.note_zh,
            noteEn: row.note_en ?? row.note_zh
        )
    }
}
