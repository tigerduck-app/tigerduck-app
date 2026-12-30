import Foundation

/// Read from the source checkout, which only a simulator's test can reach.
struct DemoFixture: Decodable {
    let studentId: String
    let password: String
    let courses: [Course]
    let assignments: [Assignment]
    let moodle: Moodle
    let mail: Mail
    let penPal: PenPal

    struct Course: Decodable {
        let courseNo: String
        let name: Text
        let classroom: String?
    }

    struct Assignment: Decodable {
        let courseNo: String
        let title: Text
    }

    struct Moodle: Decodable {
        let courses: [MoodleCourse]
    }

    struct MoodleCourse: Decodable {
        let courseNo: String
    }

    struct PenPal: Decodable {
        let name: Text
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
        case studentId, courses, assignments, moodle, mail, penPal
        case password = "school-password"
    }

    static let shared = load()

    private var moodleCourseNo: String? { moodle.courses.first?.courseNo }

    /// The first course with Moodle data, whose page has every section.
    var moodleCourseName: String {
        courses.first { $0.courseNo == moodleCourseNo }?.name.shown ?? ""
    }

    var moodleAssignmentTitle: String {
        assignments.first { $0.courseNo == moodleCourseNo }?.title.shown ?? ""
    }

    var courseNames: [String] { courses.map(\.name.shown) }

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
