import Foundation

nonisolated enum PenPalAPI {
    struct Allows: Codable, Equatable, Sendable {
        /// Of the current term and later ones.
        var latestClassTable: Bool
        var pastClassTables = false
        var clubs: Bool
        var assignments: Bool

        var sharesClassTables: Bool { latestClassTable || pastClassTables }

        enum CodingKeys: String, CodingKey {
            case latestClassTable = "latest_class_table", pastClassTables = "past_class_tables", clubs, assignments
        }
    }

    /// The switches of the caller's own a change sets; one left nil stays as it is.
    struct AllowChange: Encodable, Equatable, Sendable {
        var latestClassTable: Bool?
        var pastClassTables: Bool?
        var clubs: Bool?
        var assignments: Bool?

        enum CodingKeys: String, CodingKey {
            case latestClassTable = "latest_class_table", pastClassTables = "past_class_tables", clubs, assignments
        }
    }

    struct Student: Codable, Equatable, Sendable, Identifiable {
        let studentId: String
        let name: String?
        var moodleUserId: Int?

        var id: String { studentId }

        enum CodingKeys: String, CodingKey {
            case studentId = "student_id", name, moodleUserId = "moodle_user_id"
        }
    }

    enum PausedBy: String, Codable, Sendable {
        case me, them, both
    }

    /// The version each read would answer with now; `refused` for one the backend would refuse.
    struct Versions: Codable, Equatable, Sendable {
        static let refused = "0"

        var classTable: String
        var clubs: String
        var assignments: String

        enum CodingKeys: String, CodingKey {
            case classTable = "class_table", clubs, assignments
        }
    }

    /// `id` is the pairing's, the same for both students. A pairing's own answers carry no
    /// `paused`, `pausedBy` or `versions`; the list does.
    struct PenPal: Decodable, Equatable, Sendable, Identifiable {
        let id: UUID
        let studentId: String
        let name: String?
        let moodleUserId: Int?
        let pairedAt: Date
        /// Whether the pairing is no news to the caller: their own step made it, or a one-time code did.
        let pairedByMe: Bool?
        let allowsMe: Allows
        let iAllow: Allows
        let paused: Bool
        let pausedBy: PausedBy?
        let versions: Versions?

        enum CodingKeys: String, CodingKey {
            case id, name, paused, versions
            case studentId = "student_id", pairedAt = "paired_at", allowsMe = "allows_me", iAllow = "i_allow"
            case moodleUserId = "moodle_user_id", pairedByMe = "paired_by_me"
            case pausedBy = "paused_by"
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(UUID.self, forKey: .id)
            studentId = try container.decode(String.self, forKey: .studentId)
            name = try container.decodeIfPresent(String.self, forKey: .name)
            moodleUserId = try container.decodeIfPresent(Int.self, forKey: .moodleUserId)
            pairedAt = try container.decode(Date.self, forKey: .pairedAt)
            pairedByMe = try container.decodeIfPresent(Bool.self, forKey: .pairedByMe)
            allowsMe = try container.decode(Allows.self, forKey: .allowsMe)
            iAllow = try container.decode(Allows.self, forKey: .iAllow)
            paused = try container.decodeIfPresent(Bool.self, forKey: .paused) ?? false
            pausedBy = (try? container.decodeIfPresent(String.self, forKey: .pausedBy)).flatMap { $0 }.flatMap(PausedBy.init)
            versions = try container.decodeIfPresent(Versions.self, forKey: .versions)
        }
    }

    struct List: Decodable, Equatable, Sendable {
        let penPals: [PenPal]
        /// Whether this device alone has TigerSync and course sync both on, as the backend holds
        /// them; nil from a backend that does not say.
        var lastSharingDevice: Bool?
        /// The requests that wait for the caller's answer.
        var receivedRequests: [UUID]?
        let version: String

        enum CodingKeys: String, CodingKey {
            case penPals = "pen_pals", lastSharingDevice = "last_sharing_device", receivedRequests = "received_requests", version
        }
    }

    struct ClassTable: Decodable, Equatable, Sendable {
        struct Course: Decodable, Equatable, Sendable {
            let courseNo: String
            /// `#RRGGBB`, or nil when the owner's colour is not one.
            let color: String?

            enum CodingKeys: String, CodingKey {
                case courseNo = "course_no", color
            }
        }

        struct Term: Decodable, Equatable, Sendable {
            let semester: String
            let courses: [Course]
        }

        let terms: [Term]
        let version: String
    }

    struct Clubs: Decodable, Equatable, Sendable {
        struct Club: Codable, Equatable, Sendable {
            let id: Int
            let color: String?
        }

        let clubs: [Club]
        let version: String
    }

    /// `id` is Moodle's. The two times are the assignment's own, without the owner's extension.
    struct Assignment: Decodable, Equatable, Sendable, Identifiable {
        let id: Int
        let semester: String
        let courseNo: String
        let title: String
        let dueAt: Date?
        let cutoffAt: Date?
        let description: String
        let done: Bool

        enum CodingKeys: String, CodingKey {
            case id, semester, title, description, done
            case courseNo = "course_no", dueAt = "due_at", cutoffAt = "cutoff_at"
        }
    }

    struct Assignments: Decodable, Equatable, Sendable {
        let assignments: [Assignment]
        let version: String
    }

    /// The caller's link that never runs out.
    struct OwnLink: Codable, Equatable, Sendable {
        let link: String
        let student: Student
    }

    struct Requests: Decodable, Equatable, Sendable {
        /// One by link. A withdrawn one stays until it is cleared or runs out.
        struct Received: Decodable, Equatable, Sendable, Identifiable {
            let id: UUID
            let student: Student
            let receivedAt: Date
            let withdrawn: Bool

            enum CodingKeys: String, CodingKey {
                case id, receivedAt = "received_at", withdrawn
            }
        }

        /// One by student ID tells nothing of its student but the ID.
        struct Sent: Decodable, Equatable, Sendable, Identifiable {
            let student: Student
            let sentAt: Date

            var id: String { student.studentId }

            enum CodingKeys: String, CodingKey {
                case sentAt = "sent_at"
            }
        }

        var received: [Received] = []
        var sent: [Sent] = []

        var waiting: [Received] { received.filter { !$0.withdrawn } }
    }

    struct SentRequest: Decodable, Equatable, Sendable {
        /// Set when the other student had asked too, which pairs the two at once.
        let penPal: PenPal?

        enum CodingKeys: String, CodingKey {
            case penPal = "pen_pal"
        }
    }

    struct Block: Decodable, Equatable, Sendable, Identifiable {
        let studentId: String
        let name: String?

        var id: String { studentId }

        enum CodingKeys: String, CodingKey {
            case studentId = "student_id", name
        }
    }

    struct Blocks: Decodable, Equatable, Sendable {
        let blocks: [Block]
    }

    enum ReportReason: String, CaseIterable, Encodable, Sendable {
        case harassment, impersonation, other
    }

    struct Report: Encodable, Equatable, Sendable {
        /// The backend counts code points, of which one emoji can hold several.
        static let detailsLimit = 500

        static func limited(_ details: String) -> String {
            var room = detailsLimit
            return String(details.prefix { room -= $0.unicodeScalars.count; return room >= 0 })
        }

        let studentId: String
        let reason: ReportReason
        let details: String
        let block: Bool

        enum CodingKeys: String, CodingKey {
            case studentId = "student_id", reason, details, block
        }
    }

    /// A pairing code as its owner or the student who asked with it reads it. `student` is the
    /// other side while there is one to show, and `penPal` the pairing once made, nil again after
    /// that pairing ended. `persistent` marks a student's link rather than a one-time code: asking
    /// with it leaves a request behind, and nobody waits at the other end.
    struct CodeState: Decodable, Equatable, Sendable {
        enum Status: String, Decodable, Sendable {
            case waiting, asked, paired, gone, refused
        }

        let status: Status
        let expiresAt: Date?
        let student: Student?
        let penPal: PenPal?
        var persistent: Bool?

        enum CodingKeys: String, CodingKey {
            case status, student, persistent
            case expiresAt = "expires_at", penPal = "pen_pal"
        }
    }

    /// The backend's refusals a pen pal screen tells apart, by their `error` code.
    enum Refusal: String, Error, Equatable, Sendable {
        case codeNotFound = "code_not_found"
        case penPalNotFound = "pen_pal_not_found"
        case syncOff = "sync_off"
        case penPalLimit = "pen_pal_limit"
        case penPalUnavailable = "pen_pal_unavailable"
        case alreadyPenPals = "already_pen_pals"
        case ownCode = "own_code"
        case requestGone = "request_gone"
        case paused
        case classTableFrozen = "class_table_frozen"
        case notAllowed = "not_allowed"
        case tooManyCodes = "too_many_pen_pal_codes"
        case suspended
        case blockedByMe = "blocked_by_me"
        case requestLimit = "request_limit"
        case requestNotFound = "request_not_found"
        case requestUnavailable = "request_unavailable"
        case tooManyRequests = "too_many_pen_pal_requests"
        case studentNotFound = "student_not_found"
        case tooManyReports = "too_many_pen_pal_reports"
    }
}

nonisolated extension PenPalAPI.Allows {
    private enum EarlierKeys: String, CodingKey {
        case liveClassTable = "live_class_table"
    }

    /// A backend before 4.27.0, and a record stored from one, hold a single switch that shares every term.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let everyTerm = try decoder.container(keyedBy: EarlierKeys.self).decodeIfPresent(Bool.self, forKey: .liveClassTable) ?? false
        latestClassTable = try container.decodeIfPresent(Bool.self, forKey: .latestClassTable) ?? everyTerm
        pastClassTables = try container.decodeIfPresent(Bool.self, forKey: .pastClassTables) ?? everyTerm
        clubs = try container.decode(Bool.self, forKey: .clubs)
        assignments = try container.decode(Bool.self, forKey: .assignments)
    }
}

nonisolated extension PenPalAPI.Requests.Received {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id), student: try PenPalAPI.Student(from: decoder),
            receivedAt: try container.decode(Date.self, forKey: .receivedAt),
            withdrawn: try container.decode(Bool.self, forKey: .withdrawn)
        )
    }
}

nonisolated extension PenPalAPI.Requests.Sent {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(student: try PenPalAPI.Student(from: decoder), sentAt: try container.decode(Date.self, forKey: .sentAt))
    }
}

/// The `kind` a pen pal push carries.
nonisolated enum PenPalPush {
    static let request = "pen_pal_request"
    static let paired = "pen_pal_paired"
    static let kinds: Set<String> = [request, paired]
}
