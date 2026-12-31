import Foundation

/// Read from the source checkout, which only a simulator's test can reach.
struct DemoFixture: Decodable {
    let studentId: String
    let password: String
    let courses: [Course]
    let assignments: [Assignment]
    let moodle: Moodle
    let mail: Mail
    let penPals: [PenPal]

    struct Course: Decodable {
        let courseNo: String
        let name: Text
        let customName: Text?
        let classroom: String?

        var shownName: String { (customName ?? name).shown }
    }

    struct Assignment: Decodable {
        let courseNo: String
        let title: Text
        let completed: Bool?
    }

    struct Moodle: Decodable {
        let courses: [MoodleCourse]
    }

    struct MoodleCourse: Decodable {
        struct Section: Decodable {
            let items: [Item]
        }

        struct Item: Decodable {
            let type: String
            let html: Text?
            let files: [File]?
        }

        struct File: Decodable {
            let name: String
        }

        let courseNo: String
        let materials: [Section]?
    }

    struct PenPal: Decodable {
        let name: Text
        let nickname: Text?

        var shownName: String { (nickname ?? name).shown }
    }

    struct Mail: Decodable {
        let messages: [Message]
    }

    struct Message: Decodable {
        let subject: Text
        let date: String
        /// `drafts` or `sent`; none for the inbox.
        let folder: String?
    }

    /// A plain string, or a `{"zh", "en"}` pair.
    struct Text: Decodable {
        let byLanguage: [String: String]

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let text = try? container.decode(String.self) {
                byLanguage = ["zh": text, "en": text]
            } else {
                byLanguage = try container.decode([String: String].self)
            }
        }

        var shown: String {
            let language = Locale.preferredLanguages.first ?? "en"
            return byLanguage[language.hasPrefix("zh") ? "zh" : "en"] ?? ""
        }
    }

    enum CodingKeys: String, CodingKey {
        case studentId, courses, assignments, moodle, mail, penPals
        case password = "school-password"
    }

    static let shared = load()

    private var moodleCourseNo: String? { moodle.courses.first?.courseNo }

    /// The first course with Moodle data, whose page has every section.
    var moodleCourseName: String {
        courses.first { $0.courseNo == moodleCourseNo }?.shownName ?? ""
    }

    /// Home lists only the assignments still to do.
    var moodleAssignmentTitle: String {
        assignments.first { $0.courseNo == moodleCourseNo && $0.completed != true }?.title.shown ?? ""
    }

    private var moodleMaterials: [MoodleCourse.Item] { moodle.courses.first?.materials?.flatMap(\.items) ?? [] }

    /// The first paragraph of the first label with words; another holds only a picture.
    var moodleLabelText: String {
        moodleMaterials.filter { $0.type == "label" }
            .compactMap { $0.html?.shown.components(separatedBy: "</p>").first?.replacing(/<[^>]+>/, with: "") }
            .first { !$0.isEmpty } ?? ""
    }

    var moodleCodeFileName: String {
        moodleMaterials.flatMap { $0.files ?? [] }.first { $0.name.hasSuffix(".py") }?.name ?? ""
    }

    var courseNames: [String] { courses.map(\.shownName) }

    /// The newest received message; a draft opens in the editor instead. The dates share one
    /// offset, so their text sorts by time.
    var newestInboxSubject: String {
        mail.messages.filter { $0.folder == nil }.max { $0.date < $1.date }?.subject.shown ?? ""
    }

    private static func load() -> DemoFixture {
        let url = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "TigerDuck/Account/Demo/demo.json")
        do {
            return try JSONDecoder().decode(DemoFixture.self, from: Data(contentsOf: url))
        } catch {
            fatalError("\(url.path(percentEncoded: false)): \(error)")
        }
    }
}
