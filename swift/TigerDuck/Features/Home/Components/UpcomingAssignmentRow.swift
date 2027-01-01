import SwiftUI

struct UpcomingAssignmentRow: View {
    let assignment: AssignmentStore.Assignment
    let course: CourseStore.Course?
    let now: Date
    let policy: VisualStylePolicy
    var isGraded = false
    var shownGrade: MoodleGradeItem?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let status = assignment.status(now: now)
        let times = assignment.listedTimeLines(now: now)
        let timeLeft = times.count == 2 ? times.first : nil
        let time = times.last ?? "\u{2014}"
        HStack(spacing: TigerDuckTheme.Spacing.md) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    title(status: status, lines: nil)
                    courseName(lines: nil)
                    if let timeLeft { timeText(timeLeft, color: policy.primaryTextColor) }
                    timeText(time, color: policy.secondaryTextColor)
                    score(status: status, lines: nil)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: TigerDuckTheme.Spacing.xs) {
                        title(status: status, lines: 2)
                        Spacer(minLength: TigerDuckTheme.Spacing.xs)
                        if let timeLeft { timeText(timeLeft, color: policy.primaryTextColor).lineLimit(1).fixedSize() }
                    }
                    HStack(alignment: .firstTextBaseline, spacing: TigerDuckTheme.Spacing.sm) {
                        courseName(lines: 1)
                        Spacer(minLength: 0)
                        score(status: status, lines: 1).layoutPriority(1)
                        timeText(time, color: policy.secondaryTextColor).lineLimit(1).fixedSize()
                    }
                }
            }

            if policy.assignmentRowStyle == .groupedList {
                ButtonDisclosureIndicator()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            ([assignment.displayTitle, assignment.displayCourseName(matching: course)]
                + assignment.listedTimeLines(now: now, spoken: true)
                + [status.badgeLabel, pastDueLabel(assignment, status: status, now: now), gradedLabel, shownGrade?.spokenGrade]
                .compactMap(\.self))
                .filter { !$0.isEmpty }
                .joined(separator: ", ")
        )
    }

    private var gradedLabel: String? {
        isGraded ? String(localized: "assignment_status_graded") : nil
    }

    private func title(status: AssignmentStatus, lines: Int?) -> some View {
        Text(assignment.displayTitle)
            .font(TigerDuckTheme.Typography.body)
            .foregroundStyle(status == .archived ? policy.secondaryTextColor : policy.primaryTextColor)
            .lineLimit(lines)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func courseName(lines: Int?) -> some View {
        Text(assignment.displayCourseName(matching: course))
            .font(TigerDuckTheme.Typography.caption)
            .foregroundStyle(policy.secondaryTextColor)
            .lineLimit(lines)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func timeText(_ time: String, color: Color) -> some View {
        Text(time).font(TigerDuckTheme.Typography.caption).foregroundStyle(color)
    }

    @ViewBuilder
    private func score(status: AssignmentStatus, lines: Int?) -> some View {
        if let grade = shownGrade?.shownGrade {
            let color = status == .pending || status == .archived ? AssignmentStatus.submitted.textColor : status.textColor
            Text(verbatim: grade)
                .font(TigerDuckTheme.Typography.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(lines)
                .padding(.horizontal, 6)
                .overlay { Capsule().strokeBorder(color, lineWidth: 1).padding(.vertical, -1) }
        }
    }

    /// An ignored row is drawn without the overdue color, so VoiceOver says it is overdue.
    private func pastDueLabel(_ assignment: AssignmentStore.Assignment, status: AssignmentStatus, now: Date) -> String? {
        guard status == .archived, assignment.isPastDue(now: now) else { return nil }
        let closed = assignment.cutoffDate.map { now > $0 } ?? false
        return (closed ? AssignmentStatus.overdueRejected : .overdueAcceptable).badgeLabel
    }
}
