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
        HStack(spacing: TigerDuckTheme.Spacing.md) {
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text(assignment.displayTitle)
                        .font(TigerDuckTheme.Typography.body)
                        .foregroundStyle(status == .archived ? policy.secondaryTextColor : policy.primaryTextColor)
                        .lineLimit(stacked ? nil : 2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(courseLineLabel(for: assignment))
                        .font(TigerDuckTheme.Typography.caption)
                        .foregroundStyle(policy.secondaryTextColor)
                        .lineLimit(stacked ? nil : 1)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: stacked ? .infinity : nil, alignment: .leading)
                if !stacked {
                    Spacer(minLength: TigerDuckTheme.Spacing.xs)
                }
                trailingStatus(
                    assignment: assignment,
                    status: status,
                    now: now,
                    policy: policy,
                    stacked: stacked
                )
            }

            if policy.assignmentRowStyle == .groupedList {
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func courseLineLabel(for assignment: AssignmentStore.Assignment) -> String {
        assignment.courseLineLabel(matching: course)
    }

    private func trailingStatus(
        assignment: AssignmentStore.Assignment,
        status: AssignmentStatus,
        now: Date,
        policy: VisualStylePolicy,
        stacked: Bool
    ) -> some View {
        let times = assignment.listedTimeLines(now: now)
        let userMark = status == .archived || status == .locallyCompleted ? "*" : ""
        let spoken = (times + [status.badgeLabel, pastDueLabel(assignment, status: status, now: now)].compactMap { $0 })
            .joined(separator: ", ")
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

    /// A marked or ignored row's color no longer tells that it is overdue, so VoiceOver still says it.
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
