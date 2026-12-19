#if os(iOS)
import SwiftUI
import TigerDuckCore

enum MoodleAssignmentDetails {
    private static let markdownCache: NSCache<NSString, NSString> = {
        let cache = NSCache<NSString, NSString>()
        cache.countLimit = 300
        return cache
    }()

    static func markdown(
        ofHTML html: String,
        convert: (String) -> String = { BulletinBodyRenderer.normalize(MoodleText.markdown(fromHTML: $0)) }
    ) -> String {
        if let cached = markdownCache.object(forKey: html as NSString) { return cached as String }
        let converted = convert(html)
        markdownCache.setObject(converted as NSString, forKey: html as NSString)
        return converted
    }

    static func due(of entry: MoodleCourseAssignments.Entry, submission: MoodleAssignmentSubmission?) -> Date? {
        guard let submission else { return entry.dueDate }
        return entry.record.dueDate(extendedTo: submission.extensionDueDate)
    }

    static func submittedAt(of listed: AssignmentStore.Assignment?, submission: MoodleAssignmentSubmission?) -> Date? {
        guard let submission else { return listed?.isCompleted == true ? listed?.submittedAt : nil }
        return submission.submittedAt
    }

    enum Badge: Equatable {
        case notSubmitted
        case submitted
        case early(TimeInterval)
        case late(TimeInterval)

        var text: String {
            switch self {
            case .notSubmitted: String(localized: "assignment_detail_not_submitted")
            case .submitted: String(localized: "assignment_status_submitted")
            case .early(let lead):
                String(format: String(localized: "assignment_detail_submitted_early"), durationText(lead))
            case .late(let delay):
                String(format: String(localized: "assignment_detail_submitted_late_by"), durationText(delay))
            }
        }

        var tint: Color {
            switch self {
            case .notSubmitted: Color.textSecondary
            case .submitted, .early: .green
            case .late: AssignmentStatus.submittedLate.tint
            }
        }

        var fill: Color { tint.opacity(0.16) }

        var symbol: String { self == .notSubmitted ? "circle" : "checkmark" }
    }

    enum Deadline: Equatable {
        case left(TimeInterval, urgent: Bool)
        case passed
        case overdue(TimeInterval)

        var text: String {
            switch self {
            case .left(let time, _): String(format: String(localized: "assignment_detail_time_left"), durationText(time))
            case .passed: String(localized: "assignment_detail_due_passed")
            case .overdue(let time): String(format: String(localized: "assignment_detail_overdue_by"), durationText(time))
            }
        }

        var tint: Color {
            switch self {
            case .left(_, urgent: true): .orange
            case .left, .passed: Color.textSecondary
            case .overdue: Color.badgeRedText
            }
        }

        var isEmphasized: Bool {
            switch self {
            case .left(_, let urgent): urgent
            case .passed: false
            case .overdue: true
            }
        }

        var isOverdue: Bool {
            if case .overdue = self { true } else { false }
        }
    }

    /// A grade as the assignment page shows it, its feedback in Markdown.
    struct ShownGrade: Equatable {
        let score: String?
        let gradedAt: Date?
        let feedback: String?
    }

    /// The submission's grade, or the grade report's while no submission status is cached, such as
    /// offline before the assignment was ever opened.
    static func shownGrade(of submission: MoodleAssignmentSubmission?, report: MoodleGradeItem?) -> ShownGrade? {
        if let submission {
            return submission.grade.map {
                ShownGrade(score: $0.grade, gradedAt: $0.gradedAt, feedback: $0.feedback.map { markdown(ofHTML: $0) })
            }
        }
        guard let report, let score = report.shownGrade else { return nil }
        return ShownGrade(
            score: report.maxText.map { "\(score) / \($0)" } ?? score, gradedAt: nil,
            feedback: report.shownFeedback.isEmpty ? nil : report.shownFeedback
        )
    }

    struct Score: Equatable {
        let value: String
        let max: String?

        var spoken: String {
            guard let max else { return value }
            return "\(value), \(String(format: String(localized: "course_moodle_grade_out_of"), max))"
        }
    }

    static func isSubmitted(
        record: MoodleAssignmentRecord, listed: AssignmentStore.Assignment?, submission: MoodleAssignmentSubmission?
    ) -> Bool? {
        guard !record.noSubmissions else { return nil }
        return submission?.isSubmitted ?? listed?.isCompleted
    }

    static func badge(isSubmitted: Bool?, submittedAt: Date?, due: Date?) -> Badge? {
        guard let isSubmitted else { return nil }
        guard isSubmitted else { return .notSubmitted }
        guard let due, let submittedAt else { return .submitted }
        return submittedAt > due ? .late(submittedAt.timeIntervalSince(due)) : .early(due.timeIntervalSince(submittedAt))
    }

    static func deadline(due: Date, isSubmitted: Bool?, now: Date) -> Deadline {
        guard due < now else { return .left(due.timeIntervalSince(now), urgent: isSubmitted == false) }
        return isSubmitted == false ? .overdue(now.timeIntervalSince(due)) : .passed
    }

    static func showsCard(_ submission: MoodleAssignmentSubmission) -> Bool {
        !submission.files.isEmpty || submission.onlineText != nil || submission.submittedAt != nil
    }

    /// A grade of points over a maximum, as Moodle writes "85.00 / 100.00", splits into the two,
    /// each without the zeros ending its decimals. Any other grade, such as a letter, a percentage
    /// or a scale's word, stays whole.
    static func score(of grade: String) -> Score {
        let parts = grade.split(separator: "/", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, parts.allSatisfy({ $0.wholeMatch(of: /-?[0-9]+([.,][0-9]+)?/) != nil }) else {
            return Score(value: grade, max: nil)
        }
        return Score(
            value: MoodleGradeItem.withoutTrailingZeros(parts[0]), max: MoodleGradeItem.withoutTrailingZeros(parts[1])
        )
    }

    static func durationText(_ seconds: TimeInterval, locale: Locale = .autoupdatingCurrent) -> String {
        Duration.seconds(max(seconds, 60)).formatted(
            .units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 2,
                   fractionalPart: .hide(rounded: .down))
            .locale(locale)
        )
    }

    static func timeText(_ date: Date, locale: Locale = .autoupdatingCurrent) -> String {
        formatted(date, template: "MMMdEEEHHmm", locale: locale)
    }

    static func weekdayTimeText(_ date: Date, locale: Locale = .autoupdatingCurrent) -> String {
        let time = formatted(date, template: "HHmm", locale: locale)
        return ClassDay.later(weekday: date.scheduleWeekday).inlineCaption(time, in: AppLanguage(tag: nil))
    }

    static func monthText(_ date: Date, locale: Locale = .autoupdatingCurrent) -> String {
        formatted(date, template: "MMM", locale: locale)
    }

    private static var formatters: [String: DateFormatter] = [:]

    private static func formatted(_ date: Date, template: String, locale: Locale) -> String {
        let key = "\(template) \(locale.identifier)"
        if let formatter = formatters[key] { return formatter.string(from: date) }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = TaipeiTime.calendar
        formatter.timeZone = TaipeiTime.timeZone
        formatter.setLocalizedDateFormatFromTemplate(template)
        formatters[key] = formatter
        return formatter.string(from: date)
    }
}
#endif
