import Foundation

nonisolated struct MoodleTermForums: Codable, Sendable, Equatable {
    static let cacheName = "forums"

    static func cacheName(term: String?, current: String = CourseSelectionService.currentSemesterCode()) -> String {
        guard let term, term != current else { return cacheName }
        return "\(cacheName)-\(term)"
    }

    let courseIds: [Int]
    var forums: [MoodleForum]
}

nonisolated struct MoodleDiscussionList: Codable, Sendable, Equatable {
    let forumId: Int
    var discussions: [MoodleDiscussion]
    var pageCount: Int
    var hasMore: Bool

    var sorted: [MoodleDiscussion] { sorted(by: \.created) }

    func sorted(by date: KeyPath<MoodleDiscussion, Date>) -> [MoodleDiscussion] {
        discussions.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            if lhs[keyPath: date] != rhs[keyPath: date] { return lhs[keyPath: date] > rhs[keyPath: date] }
            return lhs.id > rhs.id
        }
    }

    mutating func append(page: [MoodleDiscussion]) {
        let known = Set(discussions.map(\.id))
        discussions += page.filter { !known.contains($0.id) }
        pageCount += 1
        hasMore = page.count == MoodleForumService.discussionsPerPage
    }
}

nonisolated struct MoodleMemberList: Codable, Sendable, Equatable {
    let ownId: Int?
    var members: [MoodleMember]

    static func cacheName(courseId: Int) -> String { "courses/\(courseId)/members" }

    /// Whether anyone but the account is there to show, which a course split into groups the
    /// account sees alone of may not have.
    var showsOthers: Bool {
        members.contains { $0.id != ownId }
    }
}

nonisolated struct MoodleDiscussionThread: Codable, Sendable, Equatable {
    let discussionId: Int
    var posts: [MoodlePost]
}

nonisolated struct MoodleCourseGrades: Codable, Sendable, Equatable {
    var items: [MoodleGradeItem]

    static func cacheName(courseId: Int) -> String { "courses/\(courseId)/grades" }

    var total: MoodleGradeItem? {
        items.first { $0.isCourseTotal && $0.isShown }
    }

    var graded: [MoodleGradeItem] {
        listed.filter(\.isShown)
    }

    var listed: [MoodleGradeItem] {
        items.filter { !$0.isCourseTotal && !$0.isCategoryTotal }
    }

    func assignmentGrade(cmId: Int) -> MoodleGradeItem? {
        items.first { $0.module == "assign" && $0.cmid == cmId && $0.itemNumber == 0 && $0.isShown }
    }
}
