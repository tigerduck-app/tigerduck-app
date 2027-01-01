import Foundation

nonisolated struct InboxItem: Codable, Equatable, Identifiable, Sendable {
    enum Content: Codable, Hashable, Sendable {
        case announcement(discussionId: Int)
        case assignment(id: Int, cmId: Int)
        case graded(assignmentId: Int, cmId: Int)
        case termGrade(term: String, courseNo: String)
        case penPalRequest(id: UUID)
        case penPalPaired(id: UUID)
    }

    struct Course: Codable, Equatable, Sendable {
        let moodleId: Int
        let courseNo: String
        let name: String
    }

    let content: Content
    let title: String
    var course: Course?
    var detail: String?
    let date: Date
    var isRead = false

    var id: Content { content }

    var assignmentId: Int? {
        switch content {
        case .assignment(let id, _), .graded(let id, _): id
        case .announcement, .termGrade, .penPalRequest, .penPalPaired: nil
        }
    }

    var isAssignmentGrade: Bool {
        if case .graded = content { true } else { false }
    }

    var isTermGrade: Bool {
        if case .termGrade = content { true } else { false }
    }

    /// The kind and the course, under the name the class table shows.
    func subtitle(customNames: [String: String]) -> String {
        let courseName = course.map { customNames[$0.courseNo] ?? $0.name } ?? ""
        return [content.nameKey.map { String(localized: $0) }, courseName].compactMap { $0 }.filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

nonisolated extension InboxItem.Content {
    /// Nil for a kind the title alone tells.
    var nameKey: LocalizedStringResource? {
        switch self {
        case .announcement: "inbox_kind_announcement"
        case .assignment: "inbox_kind_assignment"
        case .graded: "inbox_kind_graded"
        case .termGrade: "inbox_kind_term_grade"
        case .penPalRequest, .penPalPaired: nil
        }
    }
}

nonisolated enum InboxSource: String, Sendable {
    case assignments, grades, moodleNotifications, penPalRequests, penPals
}

nonisolated struct InboxDocument: Equatable, Sendable {
    static let limit = 200

    private struct Read: Codable, Equatable, Sendable {
        let at: Date
        let seen: Set<String>
    }

    private(set) var items: [InboxItem] = []
    private var reads: [String: Read] = [:]
    var isNewsForum: [Int: Bool] = [:]
    /// The term's courses by Moodle id, the numbers of those whose assignments are ignored, and the
    /// names the student gave them. A check behind a locked screen can open no other store to learn them.
    var courses: [Int: InboxItem.Course] = [:]
    var ignoredCourses: Set<String> = []
    var customNames: [String: String] = [:]
    var gradesAskedAt: Date?
    /// News no notification told yet. iOS may end the app before it does.
    var untold: Set<InboxItem.ID> = []

    func lastRead(of source: InboxSource) -> Date? { reads[source.rawValue]?.at }

    func hasSeen(_ key: String, from source: InboxSource) -> Bool {
        reads[source.rawValue]?.seen.contains(key) == true
    }

    /// Forgets that `source` found a key, so what comes under it again is listed again.
    mutating func forget(from source: InboxSource, where matches: (_ key: String) -> Bool) {
        guard let last = reads[source.rawValue] else { return }
        reads[source.rawValue] = Read(at: last.at, seen: last.seen.filter { !matches($0) })
    }

    /// Lists what `source` found and had not found before. What its first read finds is no news to the
    /// student, so it comes read. `item` returns nil for what is not to be listed, which then counts
    /// as seen all the same; `lastRead` is nil on the first read. Returns the unread ones.
    /// `firstIsNews` is for a source whose first read is news too.
    @discardableResult
    mutating func take<Found>(
        _ found: [Found], from source: InboxSource, now: Date, firstIsNews: Bool = false, key: (Found) -> String,
        item: (_ found: Found, _ lastRead: Date?) -> InboxItem?
    ) -> [InboxItem] {
        let last = reads[source.rawValue]
        let new = found.filter { last?.seen.contains(key($0)) != true }
        reads[source.rawValue] = Read(at: now, seen: (last?.seen ?? []).union(new.map(key)))
        return add(new.compactMap { found in
            var item = item(found, last?.at)
            if last == nil, !firstIsNews { item?.isRead = true }
            return item
        }).filter { !$0.isRead }
    }

    /// An item that comes again with a later date, such as an assignment graded once more, moves up
    /// and is unread.
    private mutating func add(_ new: [InboxItem]) -> [InboxItem] {
        var added: [InboxItem] = []
        for item in new {
            if let index = items.firstIndex(where: { $0.id == item.id }) {
                guard items[index].date < item.date else { continue }
                items.remove(at: index)
            }
            items.append(item)
            added.append(item)
        }
        sortAndTrim()
        return added.filter(items.contains)
    }

    /// Takes `shown` in place of every item, keeping what was read.
    mutating func replace(with shown: [InboxItem]) {
        let read = Set(items.filter(\.isRead).map(\.id))
        items = shown
        setRead(true) { read.contains($0.id) }
        sortAndTrim()
    }

    mutating func setRead(_ isRead: Bool, where matches: (InboxItem) -> Bool) {
        for index in items.indices where matches(items[index]) { items[index].isRead = isRead }
    }

    mutating func remove(where matches: (InboxItem) -> Bool) {
        items.removeAll(where: matches)
    }

    private mutating func sortAndTrim() {
        items.sort { $0.date == $1.date ? $0.title < $1.title : $0.date > $1.date }
        items = Array(items.prefix(Self.limit))
    }
}

extension InboxDocument: Codable {
    private enum CodingKeys: String, CodingKey {
        case items, reads, isNewsForum, courses, ignoredCourses, customNames, gradesAskedAt, untold
    }

    private struct Stored: Decodable {
        let item: InboxItem?

        init(from decoder: any Decoder) throws { item = try? InboxItem(from: decoder) }
    }

    /// Reads a file of another version of the app: an item it cannot read is left out alone, and a
    /// missing field starts empty.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        items = try (values.decodeIfPresent([Stored].self, forKey: .items) ?? []).compactMap(\.item)
        reads = try values.decodeIfPresent([String: Read].self, forKey: .reads) ?? [:]
        isNewsForum = try values.decodeIfPresent([Int: Bool].self, forKey: .isNewsForum) ?? [:]
        courses = try values.decodeIfPresent([Int: InboxItem.Course].self, forKey: .courses) ?? [:]
        ignoredCourses = try values.decodeIfPresent(Set<String>.self, forKey: .ignoredCourses) ?? []
        customNames = try values.decodeIfPresent([String: String].self, forKey: .customNames) ?? [:]
        gradesAskedAt = try values.decodeIfPresent(Date.self, forKey: .gradesAskedAt)
        untold = (try? values.decodeIfPresent(Set<InboxItem.ID>.self, forKey: .untold)) ?? []
    }
}
