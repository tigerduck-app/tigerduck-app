import Foundation

nonisolated enum CourseListTimetable {
    /// By course number, then by `day-period` as `SDCourse.classroomMap` is.
    typealias Rooms = [String: [String: String]]

    /// The course selection site's list of enrolled courses ends in a timetable whose cells read
    /// `course name<br>room<br>`, with the next term's rooms before the course query has them. It
    /// names no course number, so two listed courses of one name get no room.
    static func rooms(in html: String) -> Rooms {
        let rows = Markup.withoutComments(html).matches(of: /<tr[^>]*>([\s\S]*?)<\/tr>/).map { row in
            row.1.matches(of: /<td[^>]*>([\s\S]*?)<\/td>/).map { String($0.1) }
        }
        let listed = rows.compactMap { cells -> (name: String, courseNo: String)? in
            guard cells.count > 1, case let courseNo = Markup.text(cells[0]), CourseSelectionService.isCourseNo(courseNo[...]) else { return nil }
            return (Markup.text(cells[1]), courseNo)
        }
        let courseNos = Dictionary(grouping: listed, by: \.name).filter { $1.count == 1 }.compactMapValues(\.first?.courseNo)
        var rooms: Rooms = [:]
        for cells in rows where cells.count == 9 {
            let period = Markup.text(cells[0])
            guard AppConstants.Periods.chronologicalOrder.contains(period) else { continue }
            for (day, cell) in zip(1..., cells.dropFirst(2)) {
                let lines = cell.split(separator: /<\/?br\s*\/?>/.ignoresCase(), omittingEmptySubsequences: false).map { Markup.text(String($0)) }
                for (name, room) in zip(lines, lines.dropFirst()) where !room.isEmpty {
                    if let courseNo = courseNos[name] { rooms[courseNo, default: [:]]["\(day)-\(period)"] = room }
                }
            }
        }
        return rooms
    }
}

/// The rooms of the last list the site gave. Once that list is old, a room the course query names
/// may be the newer one.
nonisolated struct ListedRooms: Equatable {
    var byCourse: CourseListTimetable.Rooms = [:]
    var isFresh = false

    func rooms(of courseNo: String, queried: [CourseSearchResult]) -> [String: String] {
        let listed = byCourse[courseNo] ?? [:]
        guard !isFresh else { return listed }
        let named = queried.filter { !SDCourse.splitRoom($0.ClassRoomNo ?? "").isEmpty }.flatMap { row in
            CourseLookupService.parseNodeToSchedule(row.Node).flatMap { day, periods in periods.map { "\(day)-\($0)" } }
        }
        return listed.filter { !named.contains($0.key) }
    }
}
