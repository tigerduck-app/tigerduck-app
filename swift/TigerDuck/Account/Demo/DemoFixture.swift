import Foundation
import TigerDuckCore

/// `demo.json` is the Android app's file too.
nonisolated struct DemoFixture: Decodable, Sendable {
    let studentId: String
    let department: String?
    let schoolPassword: String
    let libraryPassword: String
    let libraryQr: LibraryQR?
    let courses: [Course]?
    /// Of the current term. `courses` does not list them.
    let withdrawnCourses: [Course]?
    let pastTerms: [PastTerm]?
    let classmates: [Classmate]?
    let penPals: [PenPal]?
    let penPalRequests: PenPalRequests?
    let assignments: [Assignment]?
    let bulletins: [Bulletin]?
    let calendar: [CalendarEntry]?
    let courseChanges: [CourseChange]?
    let scores: Scores?
    let clubs: [Club]?
    let moodle: DemoMoodle?
    let emptyClassroom: DemoClassrooms?
    let informationSystem: [PortalEntry]?
    let courseEvaluations: CourseEvaluations?

    enum CodingKeys: String, CodingKey {
        case studentId, department, libraryQr, courses, withdrawnCourses, pastTerms, classmates, penPals, penPalRequests
        case assignments, bulletins, calendar, moodle, emptyClassroom, informationSystem, courseChanges, scores, clubs, courseEvaluations
        case schoolPassword = "school-password"
        case libraryPassword = "library-password"
    }

    struct LibraryQR: Decodable, Sendable {
        let content: String
        let fakeLoggedIn: Bool?
    }

    struct Course: Decodable, Sendable {
        let courseNo: String
        let name: DemoText
        let customName: DemoText?
        let instructor: DemoText?
        let credits: Double?
        let classroom: String?
        let students: Int?
        let capacity: Int?
        /// `dimension`, `allYear` and `requireOption` are the course search's letters.
        let dimension: String?
        let allYear: String?
        let requireOption: String?
        let colorHex: String?
        let schedule: [String: [String]]?
        let classroomMap: [String: String]?
    }

    struct PastTerm: Decodable, Sendable {
        let termsAgo: Int
        let courses: [Course]
    }

    struct Classmate: Decodable, Sendable {
        let studentId: String
        let nickname: DemoText
        let courses: [Course]?
    }

    struct PenPalRequests: Decodable, Sendable {
        struct Request: Decodable, Sendable {
            let studentId: String
            /// Left out on one sent by student ID, which names nobody.
            let name: DemoText?
            let date: String
            let withdrawn: Bool?
        }

        let received: [Request]
        let sent: [Request]
    }

    /// `allowsMe` and `iAllow` are written as the backend answers them, and every switch is on where
    /// one is left out. Without `courses` the pen pal shares no class table.
    struct PenPal: Decodable, Sendable {
        struct Club: Decodable, Sendable {
            let id: Int
            let colorHex: String?
        }

        struct Assignment: Decodable, Sendable {
            let id: Int
            let courseNo: String
            let title: DemoText
            let due: String
            let description: DemoText?
        }

        let studentId: String
        let name: DemoText
        let nickname: DemoText?
        /// An `ImportedPerson.Placement`, `rotation` when left out.
        let placement: String?
        let pairedAt: String
        let pairedByMe: Bool?
        let pausedBy: PenPalAPI.PausedBy?
        let allowsMe: PenPalAPI.Allows?
        let iAllow: PenPalAPI.Allows?
        let courses: [Course]?
        let clubs: [Club]?
        let assignments: [Assignment]?
    }

    struct Assignment: Decodable, Sendable {
        let id: String
        let courseNo: String
        let courseName: DemoText?
        let title: DemoText
        let due: String
        let completed: Bool?
    }

    struct Bulletin: Decodable, Sendable {
        let id: Int?
        let title: String
        let org: String?
        let summary: String?
        let tags: [String]?
        let postedAt: String?
        let sourceUrl: String?
    }

    struct CalendarEntry: Decodable, Sendable {
        let id: String?
        let title: String
        let date: String
        let source: String?
    }

    /// A change of the course feed's kinds on the coming `weekday`, 1 for Monday to 7 for Sunday,
    /// counted from today as the class table's week is.
    struct CourseChange: Decodable, Sendable {
        let id: Int
        let courseNo: String
        let kind: String
        let weekday: Int
        let periods: [String]?
        let room: String?
        let start: String?
        let end: String?
        let note: DemoText?
    }

    /// The transcript of the current term and the regular ones before it, `termsAgo` counting back.
    struct Scores: Decodable, Sendable {
        struct Rank: Decodable, Sendable {
            let classRank: Int?
            let deptRank: Int?
            let gpa: Double?
        }

        struct Term: Decodable, Sendable {
            let termsAgo: Int
            let semester: Rank?
            let cumulative: Rank?
            let courses: [Course]?
        }

        /// `status` is a `GradeStatus`, `graded` when left out, and `creditType` a `CreditType`,
        /// `normal` when left out. `manualGrade` is what the student picked for a pending course, and
        /// a course with `gradedAt` is on the notifications page.
        struct Course: Decodable, Sendable {
            let code: String
            let name: DemoText
            let credits: Double?
            let creditType: String?
            let grade: String
            let status: String?
            let remark: String?
            let dimension: String?
            let distanceLearning: Bool?
            let manualGrade: ManualGrade?
            let gradedAt: String?
        }

        let student: DemoText?
        let terms: [Term]?
    }

    /// A club of the club directory. Its activities fall on the coming `weekday`, as the course
    /// changes do, and `type` is the activity feed's.
    struct Club: Decodable, Sendable {
        struct Activity: Decodable, Sendable {
            let id: Int
            let name: DemoText
            let weekday: Int
            let start: String
            let end: String
            let location: DemoText?
            let type: ClubActivityKind?
            let content: DemoText?
        }

        let id: Int
        let name: DemoText
        let attribute: String?
        let tagline: DemoText?
        let subscribed: Bool?
        let activities: [Activity]?
    }

    /// `category` is the portal block's id, `service-1` to `service-6`.
    struct PortalEntry: Decodable, Sendable {
        let category: String
        let name: DemoText
        let url: String
    }

    /// A question without options is a comment box.
    struct CourseEvaluations: Decodable, Sendable {
        struct Course: Decodable, Sendable {
            let courseNo: String
            let name: DemoText
            let teacher: DemoText
            let done: Bool?
            let withdrawn: Bool?
        }

        struct Question: Decodable, Sendable {
            let section: DemoText
            let title: DemoText
            let options: [DemoText]?
        }

        let courses: [Course]
        let questions: [Question]
    }

    static let bundled: DemoFixture? = load(from: .main)

    static func isDemoLibrary(_ username: String?, _ password: String?) -> Bool {
        guard let username, let password, let bundled else { return false }
        return bundled.matchesLibrary(username: username, password: password)
    }

    /// Its dates are moved so that `anchor` falls on `today`, as `DemoTime.shifted` does.
    static func load(from bundle: Bundle, today: Date = DemoTime.bundledDay) -> DemoFixture? {
        guard let url = bundle.url(forResource: "demo", withExtension: "json") else { return nil }
        do {
            return try JSONDecoder().decode(DemoFixture.self, from: DemoTime.shifted(Data(contentsOf: url), to: today))
        } catch {
            AppLogger.captureError(error, context: ["flow": "demoFixture"])
            return nil
        }
    }

    func matches(studentId: String, password: String) -> Bool {
        Self.credentialsMatch(studentId, password, id: self.studentId, password: schoolPassword)
    }

    func matchesLibrary(username: String, password: String) -> Bool {
        Self.credentialsMatch(username, password, id: studentId, password: libraryPassword)
    }

    var normalizedStudentId: String { AuthService.normalizedStudentId(studentId) }

    private static func credentialsMatch(_ studentId: String, _ password: String, id: String, password expected: String) -> Bool {
        let expectedId = AuthService.normalizedStudentId(id)
        return !expectedId.isEmpty && !expected.isEmpty
            && AuthService.normalizedStudentId(studentId) == expectedId && password == expected
    }
}

nonisolated enum DemoLanguage: String, CaseIterable, Sendable {
    case zh, en

    static var shown: DemoLanguage {
        (Bundle.main.preferredLocalizations.first ?? "en").hasPrefix("zh") ? .zh : .en
    }
}

/// A field that is a plain string or a `{"zh", "en"}` pair.
nonisolated struct DemoText: Decodable, Sendable {
    private let zh: String?
    private let en: String?

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let text = try? container.decode(String.self) {
            zh = text
            en = text
            return
        }
        let pair = try container.decode([String: String].self)
        zh = pair["zh"].flatMap { $0.isEmpty ? nil : $0 }
        en = pair["en"].flatMap { $0.isEmpty ? nil : $0 }
    }

    func text(in language: DemoLanguage) -> String {
        (language == .zh ? zh ?? en : en ?? zh) ?? ""
    }
}

nonisolated enum DemoTime {
    private static let localFormats = ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd"]

    /// The day the bundled fixture and the demo mail are moved to, read once a launch so that both
    /// move alike whenever each is first read.
    static let bundledDay = AppClock.now()

    /// `json` with every string that starts with a `yyyy-MM-dd` day moved by whole days, so that its
    /// top-level `anchor` day falls on `today`'s day in Taipei. Weekdays are not kept: what is bound
    /// to one, as course changes and clubs, carries a weekday instead of a date.
    static func shifted(_ json: Data, to today: Date) -> Data {
        guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let anchor = (root["anchor"] as? String).flatMap(day(of:)),
              let todayDay = day(of: TaipeiTime.dayKey(for: today)),
              let days = dayMath.dateComponents([.day], from: anchor, to: todayDay).day, days != 0,
              let moved = try? JSONSerialization.data(withJSONObject: shifted(root, by: days)) else { return json }
        return moved
    }

    /// Days are counted on a UTC calendar of their own: a `yyyy-MM-dd` names a day, not an instant.
    private static let dayMath: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }()

    private static func day(of text: String) -> Date? {
        guard text.wholeMatch(of: /\d{4}-\d{2}-\d{2}/) != nil else { return nil }
        return try? Date(text + "T00:00:00Z", strategy: .iso8601)
    }

    private static func shifted(_ value: Any, by days: Int) -> Any {
        switch value {
        case let text as String:
            guard let day = day(of: String(text.prefix(10))),
                  let moved = dayMath.date(byAdding: .day, value: days, to: day) else { return text }
            return String(moved.formatted(.iso8601.year().month().day()).prefix(10)) + text.dropFirst(10)
        case let list as [Any]: return list.map { shifted($0, by: days) }
        case let object as [String: Any]: return object.mapValues { shifted($0, by: days) }
        default: return value
        }
    }

    static func date(_ text: String?) -> Date? {
        guard let text = text?.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "T"),
              !text.isEmpty else { return nil }
        if let dated = try? Date(text, strategy: .iso8601) { return dated }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TaipeiTime.timeZone
        for format in localFormats {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }
}
