import SwiftUI

struct UpcomingAssignmentRow: View {
    let assignment: AssignmentStore.Assignment
    let course: CourseStore.Course?
    let now: Date
    let policy: VisualStylePolicy

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let status = assignment.status(now: now)
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = dynamicTypeSize.rowLayout
        let times = assignment.listedTimeLines(now: now)
        HStack(spacing: TigerDuckTheme.Spacing.md) {
            if !stacked, times.count == 2 {
                pairedTimes(times, status: status)
            } else {
                layout {
                    VStack(alignment: .leading, spacing: 2) {
                        title(status: status, stacked: stacked)
                        courseName(stacked: stacked)
                    }
                    .frame(maxWidth: stacked ? .infinity : nil, alignment: .leading)
                    if !stacked {
                        Spacer(minLength: TigerDuckTheme.Spacing.xs)
                    }
                    trailingStatus(times, status: status, stacked: stacked)
                }
            }

            if policy.assignmentRowStyle == .groupedList {
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }


    private func title(status: AssignmentStatus, stacked: Bool) -> some View {
        Text(assignment.displayTitle)
            .font(TigerDuckTheme.Typography.body)
            .foregroundStyle(status == .archived ? policy.secondaryTextColor : policy.primaryTextColor)
            .lineLimit(stacked ? nil : 2)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func courseName(stacked: Bool) -> some View {
        Text(assignment.displayCourseName(matching: course))
            .font(TigerDuckTheme.Typography.caption)
            .foregroundStyle(policy.secondaryTextColor)
            .lineLimit(stacked ? nil : 1)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The time left beside the title, and the date beside the course in the course's style.
    private func pairedTimes(_ times: [String], status: AssignmentStatus) -> some View {
        let mark = userMark(status)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: TigerDuckTheme.Spacing.xs) {
                title(status: status, stacked: false)
                Spacer(minLength: TigerDuckTheme.Spacing.xs)
                Text(times[0] + mark)
                    .font(timeFont(status: status))
                    .foregroundStyle(timeColor(status: status, policy: policy))
                    .lineLimit(1)
                    .fixedSize()
            }
            HStack(alignment: .firstTextBaseline, spacing: TigerDuckTheme.Spacing.xs) {
                courseName(stacked: false)
                Spacer(minLength: TigerDuckTheme.Spacing.xs)
                Text(times[1] + mark)
                    .font(TigerDuckTheme.Typography.caption)
                    .foregroundStyle(policy.secondaryTextColor)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            [assignment.displayTitle, assignment.displayCourseName(matching: course), spokenStatus(times, status: status)]
                .filter { !$0.isEmpty }
                .joined(separator: ", ")
        )
    }

    private func userMark(_ status: AssignmentStatus) -> String {
        status == .archived || status == .locallyCompleted ? "*" : ""
    }

    private func spokenStatus(_ times: [String], status: AssignmentStatus) -> String {
        (times + [status.badgeLabel, pastDueLabel(assignment, status: status, now: now)].compactMap { $0 })
            .joined(separator: ", ")
    }

    private func trailingStatus(_ times: [String], status: AssignmentStatus, stacked: Bool) -> some View {
        let userMark = userMark(status)
        let spoken = spokenStatus(times, status: status)
        return VStack(alignment: stacked ? .leading : .trailing, spacing: 2) {
            ForEach(times.isEmpty ? ["\u{2014}"] : times, id: \.self) { line in
                Text(line + userMark)
                    .font(timeFont(status: status))
                    .foregroundStyle(timeColor(status: status, policy: policy))
                    .lineLimit(stacked ? nil : 1)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityHidden(spoken.isEmpty)
    }

    /// A marked or ignored row is drawn without the overdue color, so VoiceOver says it is overdue.
    private func pastDueLabel(_ assignment: AssignmentStore.Assignment, status: AssignmentStatus, now: Date) -> String? {
        guard status == .archived || status == .locallyCompleted, assignment.isPastDue(now: now) else { return nil }
        let closed = assignment.cutoffDate.map { now > $0 } ?? false
        return (closed ? AssignmentStatus.overdueRejected : .overdueAcceptable).badgeLabel
    }

    private func timeFont(status: AssignmentStatus) -> Font {
        let base = TigerDuckTheme.Typography.caption
        return status.usesEmphasis ? base.weight(.bold) : base
    }

    private func timeColor(status: AssignmentStatus, policy: VisualStylePolicy) -> Color {
        switch status {
        case .pending: policy.primaryTextColor
        case .submitted, .locallyCompleted: .green
        case .submittedLate: .orange
        case .overdueAcceptable, .overdueRejected: .badgeRed
        case .archived: policy.secondaryTextColor
        }
    }
}
