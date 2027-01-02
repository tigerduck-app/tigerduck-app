import Defaults
import Foundation
import SwiftData

@Model
final class SDAssignment {
    @Attribute(.unique) var assignmentId: String
    var courseNo: String
    var courseName: String
    var title: String
    var dueDate: Date?
    var isCompleted: Bool
    var isArchived: Bool
    var moodleUrl: String?
    var cutoffDate: Date?
    var submittedAt: Date?
    var originalDueDate: Date?
    var extensionDueDate: Date?
    @Transient var isIgnoredByCourse = false
    @Transient var semester: String? = nil
    @Transient var publishedAt: Date? = nil

    init(
        assignmentId: String,
        courseNo: String,
        courseName: String,
        title: String,
        dueDate: Date?,
        isCompleted: Bool = false,
        isArchived: Bool = false,
        moodleUrl: String? = nil,
        cutoffDate: Date? = nil,
        submittedAt: Date? = nil,
        extensionDueDate: Date? = nil,
        semester: String? = nil,
        publishedAt: Date? = nil
    ) {
        self.assignmentId = assignmentId
        self.courseNo = courseNo
        self.courseName = courseName
        self.title = title
        self.dueDate = dueDate
        self.isCompleted = isCompleted
        self.isArchived = isArchived
        self.moodleUrl = moodleUrl
        self.cutoffDate = cutoffDate
        self.submittedAt = submittedAt
        self.originalDueDate = dueDate
        self.extensionDueDate = extensionDueDate
        self.semester = semester
        self.publishedAt = publishedAt
        extend(to: extensionDueDate)
    }

    func extend(to extensionDate: Date?) {
        extensionDueDate = extensionDate
        dueDate = MoodleAssignmentRecord.dueDate(originalDueDate, extendedTo: extensionDate)
    }

    var isOverdue: Bool {
        !isCompleted && isPastDue(now: AppClock.now())
    }

    func isPastDue(now: Date) -> Bool {
        dueDate.map { $0 < now } ?? false
    }

    func status(now: Date = AppClock.now()) -> AssignmentStatus {
        isArchived && !isCompleted ? .archived : moodleStatus(now: now)
    }

    func moodleStatus(now: Date = AppClock.now()) -> AssignmentStatus {
        if isCompleted {
            if let submittedAt, let dueDate, submittedAt > dueDate {
                return .submittedLate
            }
            return .submitted
        }
        guard isPastDue(now: now) else { return .pending }
        if let cutoffDate, now > cutoffDate {
            return .overdueRejected
        }
        return .overdueAcceptable
    }

    var calendarEventId: String { "moodle-\(assignmentId)" }

    var moodleDeepLink: URL? {
        guard let moodleUrl,
              let targetURL = URL(string: moodleUrl) else {
            return nil
        }

        let redirectTarget = targetURL.path + (targetURL.query.map { "?\($0)" } ?? "")
        return AppConstants.moodleDeepLink(redirectingTo: redirectTarget)
    }

    static func moodleUrl(cmId: Int) -> String {
        "\(AppConstants.moodleBaseURL.absoluteString)/mod/assign/view.php?id=\(cmId)"
    }

    var moodleCmId: Int? {
        let items = moodleUrl.flatMap { URLComponents(string: $0) }?.queryItems
        return items?.first { $0.name == "id" }?.value.flatMap(Int.init)
    }

    var moodleWebURL: URL? {
        guard let moodleUrl else { return nil }
        return URL(string: moodleUrl)
    }

    var moodleOpenURL: URL? {
        #if os(macOS)
        switch Defaults[.moodleOpenTarget] {
        case .app: return moodleDeepLink
        case .browser: return moodleWebURL
        }
        #else
        return moodleDeepLink
        #endif
    }
}
