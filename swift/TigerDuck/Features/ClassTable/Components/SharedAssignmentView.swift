#if os(iOS)
import SwiftUI

struct SharedAssignmentView: View {
    let opened: SharedAssignment
    var current: (SharedAssignment) -> SharedAssignment? = { $0 }
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let assignment = current(opened) {
            page(assignment)
        } else {
            Color.backgroundPrimary.onAppear { dismiss() }
        }
    }

    private func page(_ assignment: SharedAssignment) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.xl) {
                Text(verbatim: assignment.title)
                    .font(.title2.bold())
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if let due = assignment.due {
                    LabeledContent(String(localized: "assignment_detail_due")) {
                        Text(verbatim: due.fullDateTimeString).monospacedDigit().accessibilityLabel(due.spokenDateTime)
                    }
                }
                if !assignment.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Divider()
                    Text(verbatim: assignment.description)
                        .font(TigerDuckTheme.Typography.body)
                        .foregroundStyle(Color.textPrimary)
                        .textSelection(.enabled)
                }
            }
            .padding(.horizontal, TigerDuckTheme.Spacing.lg)
            .padding(.top, TigerDuckTheme.Spacing.xxl)
            .padding(.bottom, TigerDuckTheme.Spacing.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.backgroundPrimary)
        .moodleArticleChrome()
    }
}
#endif
