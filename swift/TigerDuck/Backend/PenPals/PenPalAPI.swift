import Foundation

nonisolated enum PenPalAPI {
    struct Allows: Codable, Equatable, Sendable {
        var liveClassTable: Bool
        var clubs: Bool
        var assignments: Bool

        enum CodingKeys: String, CodingKey {
            case liveClassTable = "live_class_table", clubs, assignments
        }
    }

    /// The switches of the caller's own a change sets; one left nil stays as it is.
    struct AllowChange: Encodable, Equatable, Sendable {
        var liveClassTable: Bool?
        var clubs: Bool?
        var assignments: Bool?

        enum CodingKeys: String, CodingKey {
            case liveClassTable = "live_class_table", clubs, assignments
        }
    }

    struct Student: Decodable, Equatable, Sendable {
        let studentId: String
        let name: String?

        enum CodingKeys: String, CodingKey {
            case studentId = "student_id", name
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
        let pairedAt: Date
        let allowsMe: Allows
        let iAllow: Allows
        let paused: Bool
        let pausedBy: PausedBy?
        let versions: Versions?

        enum CodingKeys: String, CodingKey {
            case id, name, paused, versions
            case studentId = "student_id", pairedAt = "paired_at", allowsMe = "allows_me", iAllow = "i_allow"
            case pausedBy = "paused_by"
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(UUID.self, forKey: .id)
            studentId = try container.decode(String.self, forKey: .studentId)
            name = try container.decodeIfPresent(String.self, forKey: .name)
            pairedAt = try container.decode(Date.self, forKey: .pairedAt)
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
        let version: String

        enum CodingKeys: String, CodingKey {
            case penPals = "pen_pals", lastSharingDevice = "last_sharing_device", version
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

    struct Inviter: Decodable, Equatable, Sendable {
        let student: Student
    }

    struct IssuedCode: Decodable, Equatable, Sendable {
        let id: UUID
        let code: String
        let link: String
        let expiresAt: Date

        enum CodingKeys: String, CodingKey {
            case id, code, link
            case expiresAt = "expires_at"
        }
    }

    /// A pairing code as its owner or the student who asked with it reads it. `student` is the
    /// other side while there is one to show, and `penPal` the pairing once made, nil again after
    /// that pairing ended.
    struct CodeState: Decodable, Equatable, Sendable {
        enum Status: String, Decodable, Sendable {
            case waiting, asked, paired, gone, refused
        }

        let status: Status
        let expiresAt: Date?
        let student: Student?
        let penPal: PenPal?

        enum CodingKeys: String, CodingKey {
            case status, student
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
    }
}
