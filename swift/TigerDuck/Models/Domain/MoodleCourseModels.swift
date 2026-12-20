import Foundation

nonisolated struct MoodleForum: Codable, Sendable, Hashable, Identifiable {
    let id: Int
    let courseId: Int
    let type: String
    let name: String
    let cmid: Int
    var discussionCount: Int
    var unreadPostCount: Int
    var intro: String? = nil

    var isNews: Bool { type == "news" }
}

nonisolated struct MoodleDiscussion: Codable, Sendable, Hashable, Identifiable {
    let id: Int
    let postId: Int
    let title: String
    let message: String
    let preview: String
    let created: Date
    let modified: Date
    let isPinned: Bool
    var unreadCount: Int
    let replyCount: Int
    let authorName: String?
    let attachments: [MoodleFile]
    var authorId: Int? = nil
}

nonisolated struct MoodlePost: Codable, Sendable, Hashable, Identifiable {
    let id: Int
    let parentId: Int?
    let subject: String
    let message: String
    let created: Date?
    let authorName: String?
    let attachments: [MoodleFile]
    var isUnread: Bool
    let isDeleted: Bool
}

nonisolated struct MoodleFile: Codable, Sendable, Hashable {
    let name: String
    let size: Int
    let url: String
    let mimeType: String?
    let modified: Date?
    var path: String? = nil
}

nonisolated struct MoodleCourseMaterials: Codable, Sendable, Equatable {
    var sections: [MoodleMaterialSection]
    /// Every section Moodle listed, those with nothing to show included, which section dates count.
    var sectionNames: [MoodleSectionName]? = nil
    /// Set when the private access key could not be read, so the value check ran without it: the
    /// page text is shown from memory and never written to disk.
    var pageTextIsUnchecked = false

    private enum CodingKeys: String, CodingKey {
        case sections, sectionNames
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(pageTextIsUnchecked ? sectionsWithoutPageText : sections, forKey: .sections)
        try container.encodeIfPresent(sectionNames, forKey: .sectionNames)
    }

    private var sectionsWithoutPageText: [MoodleMaterialSection] {
        sections.compactMap { section in
            let materials = section.materials.filter { if case .text = $0.content { false } else { true } }
            guard !materials.isEmpty else { return nil }
            return MoodleMaterialSection(id: section.id, name: section.name, materials: materials, number: section.number)
        }
    }

    var count: Int {
        sections.reduce(0) { total, section in
            section.materials.reduce(total + (section.summary == nil ? 0 : 1)) { $0 + $1.count }
        }
    }
}

nonisolated struct MoodleMaterialSection: Codable, Sendable, Hashable, Identifiable {
    let id: Int
    let name: String
    let materials: [MoodleMaterial]
    /// Moodle's section number, 0 for the general section.
    var number: Int? = nil
    var summary: MoodlePageText? = nil
}

nonisolated struct MoodleSectionName: Codable, Sendable, Hashable {
    let id: Int
    let number: Int?
    let name: String
}

/// A label's or a section summary's HTML and text, with every Moodle credential removed before
/// either is stored (`MoodleCredentialScrub`).
nonisolated struct MoodlePageText: Codable, Sendable, Hashable {
    let html: String
    let text: String
    /// A link, an image, an embed or a table.
    let hasRichContent: Bool
    /// Each kind once, in the order it first appears.
    let media: [MoodlePageMedia]
    /// Nil for a copy the backend does not store: hidden, not visible to the user, or restricted.
    var reportVersion: String? = nil

    var hasImage: Bool { media.contains(.image) }
}

nonisolated enum MoodlePageMedia: String, Codable, Sendable, Hashable {
    case image
    case video
    case website
    case audio
}

nonisolated struct MoodleMaterial: Codable, Sendable, Hashable, Identifiable {
    enum Content: Codable, Sendable, Hashable {
        case file(MoodleFile)
        case folder([MoodleFile])
        case link(URL)
        case text(MoodlePageText)
    }

    let id: Int
    let instance: Int
    let module: String
    let name: String
    let content: Content

    var count: Int {
        switch content {
        case .file, .link: 1
        case .folder(let files): files.count
        case .text: 1
        }
    }
}

nonisolated struct MoodleGradeItem: Codable, Sendable, Hashable, Identifiable {
    let id: Int
    let name: String
    let type: String
    let module: String?
    let cmid: Int?
    let grade: String?
    let maxGrade: Double?
    let isHidden: Bool
    let feedback: String
    /// 0 for an activity's own grade; an outcome of the same activity counts from 1000.
    var itemNumber: Int? = nil

    var isCourseTotal: Bool { type == "course" }
    var isCategoryTotal: Bool { type == "category" }
    var isShown: Bool { grade != nil && !isHidden }
    var shownFeedback: String { isShown ? feedback : "" }
}

nonisolated struct MoodleCourseSummary: Codable, Sendable, Equatable {
    let html: String
    let text: String
    let names: [String]
    var format: String? = nil
    var startDate: Date? = nil

    static let empty = MoodleCourseSummary(html: "", text: "", names: [])

    func isWorthShowing(besides codes: [String]) -> Bool {
        guard text.contains(where: \.isLetter) else { return false }
        let summary = Self.comparable(text)
        return !(names + codes).contains { Self.comparable($0) == summary }
    }

    private static func comparable(_ text: String) -> String {
        text.filter { !$0.isWhitespace }.lowercased()
    }
}

nonisolated struct MoodleMember: Codable, Sendable, Hashable, Identifiable {
    let id: Int
    let fullName: String
    let idNumber: String?
    let email: String?
    let groups: [String]
    let roles: [Role]
    let pictureURL: URL?
    let description: String
    let interests: [String]
    let fields: [Field]

    nonisolated struct Role: Codable, Sendable, Hashable {
        let shortName: String
        let name: String
        let sortOrder: Int
    }

    nonisolated struct Field: Codable, Sendable, Hashable {
        let name: String
        let value: String
    }
}
