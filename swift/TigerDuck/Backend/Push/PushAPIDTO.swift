import Foundation

enum PushAPI {

    nonisolated struct DeviceRegisterRequest: Encodable, Sendable {
        let client_device_id: String
        let platform: String
        let device_class: String?
        let app_version: String?
        var app_build: String? = nil
        let os_version: String?
        let device_model: String?
        let locale: String?
        let push_token: PushTokenIn?
        let cloud_sync_enabled: Bool?
        let bulletin_push_enabled: Bool?
        let server_push_enabled: Bool?
        let device_secret: String?
        var notification_permission: String? = nil
        var app_icons: [String]? = nil
        /// Sent by the apps that can open a pen pal push. The backend sends none to a device without it.
        var pen_pal_push_enabled: Bool? = nil
    }

    nonisolated struct PushTokenIn: Encodable, Sendable {
        let provider: String
        let token_kind: String
        let token_value: String
        let bundle_id: String
        let environment: String
        let scope_key: String
    }

    struct AnonymousDeviceRequest: Encodable, Sendable {
        let device_id: String
        let platform: String
        let device_class: String
        let push_token: String?
        let bundle_id: String
        let server_push_enabled: Bool?
        let device_secret: String?
    }

    struct DeviceRegisterResponse: Decodable, Sendable {
        let device_id: String
        let push_token_id: Int?
    }

    nonisolated struct HolidayOverrideRequest: Encodable, Sendable {
        let notify: Bool
        let ageMs: Int64

        enum CodingKeys: String, CodingKey {
            case notify
            case ageMs = "age_ms"
        }
    }

    nonisolated struct HolidayOverrideResponse: Decodable, Sendable {
        let notify: Bool
        let applied: Bool
    }

    nonisolated struct DevicePreferencesRequest: Codable, Sendable {
        var serverPushEnabled: Bool?
        var syncCourses: Bool?
        var syncCourseColors: Bool?
        var syncCourseNames: Bool?
        var syncAssignments: Bool?
        var syncAssignmentReminders: Bool?
        var syncLiveActivity: Bool?
        var cloudSyncEnabled: Bool?
        var bulletinPushEnabled: Bool?
        var penPalPushEnabled: Bool?
        var notificationPermission: String?

        enum CodingKeys: String, CodingKey {
            case notificationPermission = "notification_permission"
            case serverPushEnabled = "server_push_enabled"
            case syncCourses = "sync_courses"
            case syncCourseColors = "sync_course_colors"
            case syncCourseNames = "sync_course_names"
            case syncAssignments = "sync_assignments"
            case syncAssignmentReminders = "sync_assignment_reminders"
            case syncLiveActivity = "sync_live_activity"
            case cloudSyncEnabled = "cloud_sync_enabled"
            case bulletinPushEnabled = "bulletin_push_enabled"
            case penPalPushEnabled = "pen_pal_push_enabled"
        }
    }

    nonisolated struct DevicePreferencesResponse: Codable, Sendable {
        let deviceId: String
        let serverPushEnabled: Bool
        let syncCourses: Bool
        let syncCourseColors: Bool
        let syncCourseNames: Bool
        let syncAssignments: Bool
        let syncAssignmentReminders: Bool
        let syncLiveActivity: Bool
        let cloudSyncEnabled: Bool
        let bulletinPushEnabled: Bool
        var penPalPushEnabled: Bool?

        enum CodingKeys: String, CodingKey {
            case deviceId = "device_id"
            case serverPushEnabled = "server_push_enabled"
            case syncCourses = "sync_courses"
            case syncCourseColors = "sync_course_colors"
            case syncCourseNames = "sync_course_names"
            case syncAssignments = "sync_assignments"
            case syncAssignmentReminders = "sync_assignment_reminders"
            case syncLiveActivity = "sync_live_activity"
            case cloudSyncEnabled = "cloud_sync_enabled"
            case bulletinPushEnabled = "bulletin_push_enabled"
            case penPalPushEnabled = "pen_pal_push_enabled"
        }
    }

    enum ScenarioKind: String, Codable, Sendable {
        case classPreparing
        case inClass
        case assignmentUrgent
    }

    struct ScheduleEvent: Codable, Sendable {
        let sourceId: String
        let scenario: ScenarioKind
        let fireAt: Date
        let snapshot: LiveActivitySnapshot

        enum CodingKeys: String, CodingKey {
            case sourceId = "source_id"
            case scenario
            case fireAt = "fire_at"
            case snapshot
        }
    }

    nonisolated struct SyncAppliedReport: Encodable, Sendable {
        let result: String
        let code: String?
    }

    struct ScheduleSyncRequest: Encodable, Sendable {
        let events: [ScheduleEvent]
    }

    struct ScheduleSyncResponse: Codable, Sendable {
        let pending: Int
        let replaced: Int
    }

    #if os(iOS)
    struct LiveActivityRegisterV3Request: Encodable, Sendable {
        let activity_id: String
        let source_id: String
        let update_token_hex: String
        let countdown_target: String?
        let snapshot: LiveActivitySnapshot
        let bundle_id: String
        let environment: String?
    }

    struct LiveActivityTokenRegisterResponse: Codable, Sendable {
        let tokenId: Int
        let endJobId: Int?

        enum CodingKeys: String, CodingKey {
            case tokenId = "token_id"
            case endJobId = "end_job_id"
        }
    }
    #endif

    struct UpdateCredentialsRequest: Encodable, Sendable {
        let moodleToken: String
        let moodlePrivateToken: String?

        enum CodingKeys: String, CodingKey {
            case moodleToken = "moodle_token"
            case moodlePrivateToken = "moodle_private_token"
        }
    }

    struct UpdateCredentialsResponse: Decodable, Sendable {
        let updated: Bool
    }

    nonisolated struct AssignmentOverrideRequest: Encodable, Sendable {
        let localStatus: String
        let ageMs: Int64

        enum CodingKeys: String, CodingKey {
            case localStatus = "local_status"
            case ageMs = "age_ms"
        }
    }

    nonisolated struct AssignmentOverrideResponse: Decodable, Sendable {
        let localStatus: String
        let applied: Bool

        enum CodingKeys: String, CodingKey {
            case localStatus = "local_status"
            case applied
        }
    }

    nonisolated struct CourseOverrideRequest: Encodable, Sendable {
        let colorHex: String?
        let customName: String?
        let locale: String?
        var ignoreAssignments: Bool? = nil
        var moodleCourseId: Int? = nil
        var ageMs: Int64? = nil
        var hlc: Int64? = nil

        enum CodingKeys: String, CodingKey {
            case colorHex = "color_hex"
            case customName = "custom_name"
            case locale
            case ignoreAssignments = "ignore_assignments"
            case moodleCourseId = "moodle_course_id"
            case ageMs = "age_ms"
            case hlc
        }
    }

    nonisolated struct CourseOverrideResponse: Decodable, Sendable {
        nonisolated enum Field: String, Sendable {
            case colorHex = "color_hex"
            case customName = "custom_name"
            case ignoreAssignments = "ignore_assignments"
        }

        let colorHex: String?
        let customNames: [String: String]
        let ignoreAssignments: Bool
        let applied: Set<Field>

        enum CodingKeys: String, CodingKey {
            case colorHex = "color_hex"
            case customNames = "custom_names"
            case ignoreAssignments = "ignore_assignments"
            case applied
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            colorHex = try c.decodeIfPresent(String.self, forKey: .colorHex)
            customNames = try c.decodeIfPresent([String: String].self, forKey: .customNames) ?? [:]
            ignoreAssignments = try c.decode(Bool.self, forKey: .ignoreAssignments)
            applied = Set((try c.decodeIfPresent([String].self, forKey: .applied) ?? []).compactMap(Field.init(rawValue:)))
        }
    }

    nonisolated struct CourseUploadEntry: Encodable, Sendable {
        let semester: String
        let courseNo: String
        let courseName: String
        let courseNameEn: String?
        let moodleId: String?
        let credits: Double?
        let classroom: String?
        let instructors: [String]?
        let scheduleJson: [String: [String]]?
        let classroomMap: [String: String]?

        enum CodingKeys: String, CodingKey {
            case semester
            case courseNo = "course_no"
            case courseName = "course_name"
            case courseNameEn = "course_name_en"
            case moodleId = "moodle_id"
            case credits
            case classroom
            case instructors
            case scheduleJson = "schedule_json"
            case classroomMap = "classroom_map"
        }
    }

    nonisolated struct CourseUploadRequest: Encodable, Sendable {
        let courses: [CourseUploadEntry]
        var handAddedCourses: [CourseAdd]?
        var completeRosterTerms: [String]?
        /// Courses withdrawn from in the second round, none of them in `courses`. With a list, empty
        /// too, the backend unmarks a withdrawn course that `courses` names; with nil it leaves the
        /// mark. A course in neither keeps its mark either way.
        var withdrawnCourses: [CourseUploadEntry]?

        enum CodingKeys: String, CodingKey {
            case courses
            case withdrawnCourses = "withdrawn_courses"
            case handAddedCourses = "adds"
            case completeRosterTerms = "roster_terms"
        }
    }

    nonisolated struct CourseAdd: Encodable, Sendable {
        let courseKey: String
        var ageMs: Int64? = nil

        enum CodingKeys: String, CodingKey {
            case courseKey = "course_key"
            case ageMs = "age_ms"
        }
    }

    nonisolated enum CourseDeleteKind: String, Sendable {
        case hide
        case remove
    }

    nonisolated static func clock(of date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1_000_000).rounded(.down))
    }

    nonisolated static func date(ofClock clock: Int64) -> Date {
        Date(timeIntervalSince1970: TimeInterval(clock) / 1_000_000)
    }

    nonisolated struct AssignmentUploadEntry: Encodable, Sendable {
        let moodleAssignmentId: Int
        let courseNo: String
        let courseName: String
        let title: String
        let dueAt: String?
        let moodleUrl: String?
        let isSubmitted: Bool
        let grade: String?

        enum CodingKeys: String, CodingKey {
            case moodleAssignmentId = "moodle_assignment_id"
            case courseNo = "course_no"
            case courseName = "course_name"
            case title
            case dueAt = "due_at"
            case moodleUrl = "moodle_url"
            case isSubmitted = "is_submitted"
            case grade
        }
    }

    nonisolated struct AssignmentUploadRequest: Encodable, Sendable {
        let assignments: [AssignmentUploadEntry]
    }

    nonisolated struct SyncChangesPage: Decodable, Equatable, Sendable {
        let currentRevision: Int
        let returnedUntilRevision: Int
        let hasMore: Bool
        let changes: [Change]

        nonisolated struct Change: Decodable, Equatable, Sendable {
            let revision: Int
            let entityType: String

            enum CodingKeys: String, CodingKey {
                case revision
                case entityType = "entity_type"
            }
        }

        enum CodingKeys: String, CodingKey {
            case currentRevision = "current_revision"
            case returnedUntilRevision = "returned_until_revision"
            case hasMore = "has_more"
            case changes
        }
    }
}
