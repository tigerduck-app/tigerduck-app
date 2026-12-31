import SwiftUI

struct CourseDetailAssignments: View {
    let assignments: [AssignmentStore.Assignment]
    let open: (AssignmentStore.Assignment) -> Void

    @ViewBuilder
    var body: some View {
        if !assignments.isEmpty {
            Divider()
                .padding(.horizontal, TigerDuckTheme.Spacing.lg)

            Text(String(localized: "course_detail_incomplete_assignments"))
                .font(TigerDuckTheme.Typography.headline)
                .foregroundStyle(Color.textPrimary)
                .padding(.horizontal, TigerDuckTheme.Spacing.lg)

            ForEach(Array(assignments.enumerated()), id: \.element.assignmentId) { _, assignment in
                Button {
                    open(assignment)
                } label: {
                    HStack {
                        Image(systemName: "doc.text")
                            .foregroundStyle(.tint)
                        VStack(alignment: .leading) {
                            Text(assignment.displayTitle)
                                .font(TigerDuckTheme.Typography.body)
                                .foregroundStyle(Color.textPrimary)
                            let due = String(localized: "course_detail_due_prefix")
                            Text(String(format: due, assignment.dueDate?.dateTimeString() ?? "—"))
                                .accessibilityLabel(String(format: due, assignment.dueDate?.dateTimeString(spoken: true) ?? ""))
                                .font(TigerDuckTheme.Typography.caption)
                                .foregroundStyle(assignment.isOverdue ? Color.badgeRedText : Color.textSecondary)
                                .accessibilityHidden(assignment.dueDate == nil)
                        }
                        Spacer()
                        AssignmentRowAccessory()
                    }
                    .cardPadding()
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .presetCard()
                .padding(.horizontal, TigerDuckTheme.Spacing.lg)
            }
        }
    }
}
