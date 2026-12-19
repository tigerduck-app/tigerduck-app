import SwiftUI

struct MoodleAssignmentsView: View {
    let store: MoodleCourseStore
    let policy: VisualStylePolicy
    let refresh: () async -> Void
    let open: (MoodleCourseAssignments.Entry) -> Void

    struct Row: Identifiable {
        let entry: MoodleCourseAssignments.Entry
        let status: AssignmentStatus?
        var grade: MoodleGradeItem? = nil

        var id: Int { entry.id }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            ScrollView {
                card(Self.rows(of: store.assignments.list, grades: store.grades.value, now: AppClock.now()))
                    .padding(.horizontal, TigerDuckTheme.Spacing.lg)
                    .padding(.vertical, TigerDuckTheme.Spacing.xs)
            }
        }
        .background(Color.backgroundPrimary)
        .moodleListChrome(
            title: String(localized: "course_detail_assignments_label"),
            page: .assignments(courseId: store.courseId),
            refresh: {
                async let grades: Void = store.refreshGrades()
                await refresh()
                await grades
            }
        )
        .moodleAutoRefresh(every: store.grades.ttl, fetchedAt: { store.grades.fetchedAt }) {
            await store.refreshGrades()
        }
    }

    #if os(macOS)
    static let rowAccessory = "arrow.up.right.square"
    #else
    static let rowAccessory = "chevron.right"
    #endif

    static func rows(
        of entries: [MoodleCourseAssignments.Entry], grades: MoodleCourseGrades? = nil, now: Date
    ) -> [Row] {
        entries.partitionedByDueDate(\.dueDate, title: \.title, now: now).map { entry in
            Row(
                entry: entry, status: entry.listed.flatMap { shownStatus(of: $0, now: now) },
                grade: grades?.assignmentGrade(cmId: entry.record.cmId)
            )
        }
    }

    static func shownStatus(of assignment: AssignmentStore.Assignment, now: Date) -> AssignmentStatus? {
        switch assignment.moodleStatus(now: now) {
        case .submitted: .submitted
        case .submittedLate: .submittedLate
        case .overdueAcceptable, .overdueRejected: .overdueAcceptable
        case .pending, .archived, .locallyCompleted: nil
        }
    }

    private func card(_ rows: [Row]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if index > 0 {
                    Divider().padding(.leading, TigerDuckTheme.Spacing.lg)
                }
                Button {
                    open(row.entry)
                } label: {
                    MoodleAssignmentRow(row: row)
                }
                .buttonStyle(.plain)
                .moodleRowHover()
            }
        }
        .presetCard(policy: policy)
    }
}

private struct MoodleAssignmentRow: View {
    let row: MoodleAssignmentsView.Row

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = dynamicTypeSize.rowLayout
        HStack(spacing: TigerDuckTheme.Spacing.md) {
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.entry.title)
                        .font(TigerDuckTheme.Typography.body)
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(stacked ? nil : 2)
                        .multilineTextAlignment(.leading)
                    if let grade = row.grade, let shown = grade.shownGrade {
                        Text(verbatim: grade.maxText.map { "\(shown) / \($0)" } ?? shown)
                            .font(TigerDuckTheme.Typography.caption)
                            .monospacedDigit()
                            .foregroundStyle(Color.textSecondary)
                            .accessibilityLabel(grade.spokenGrade)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: stacked ? .leading : .trailing, spacing: 2) {
                    if let status = row.status, let label = status.badgeLabel {
                        Text(label)
                            .font(TigerDuckTheme.Typography.caption.weight(.semibold))
                            .foregroundStyle(status.tint)
                    }
                    Text(row.entry.dueDate?.absoluteTimeString ?? "—")
                        .font(TigerDuckTheme.Typography.caption)
                        .monospacedDigit()
                        .foregroundStyle(Color.textSecondary)
                        .accessibilityHidden(row.entry.dueDate == nil)
                }
                .fixedSize()
            }
            Image(systemName: MoodleAssignmentsView.rowAccessory)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.textSecondary.opacity(0.5))
                .accessibilityHidden(true)
        }
        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
        .padding(.vertical, TigerDuckTheme.Spacing.md)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

}
