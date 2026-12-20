import SwiftUI
import TigerDuckCore

struct SemesterSection: View {
    let term: String
    let courses: [CourseGrade]
    let gpaPoint: GPATrendPoint?
    let isCollapsed: Bool
    let policy: VisualStylePolicy
    let onToggle: () -> Void
    let onCourseTap: (CourseGrade) -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            if !isCollapsed {
                Divider()
                    .background(Color.textPrimary.opacity(0.08))
                VStack(spacing: 0) {
                    ForEach(Array(courses.enumerated()), id: \.element.id) { offset, course in
                        if offset > 0 {
                            Divider()
                                .background(Color.textPrimary.opacity(0.05))
                                .padding(.leading, TigerDuckTheme.Spacing.md)
                        }
                        ScoreCourseRow(course: course) { onCourseTap(course) }
                    }
                }
            }
        }
        .presetCard(policy: policy)
        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
    }

    private var header: some View {
        Button(action: onToggle) {
            HStack(alignment: .center, spacing: TigerDuckTheme.Spacing.md) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(displayTerm)
                        .font(TigerDuckTheme.Typography.headline)
                        .foregroundStyle(Color.textPrimary)
                    HStack(spacing: TigerDuckTheme.Spacing.sm) {
                        statPill(icon: "number", text: creditsText)
                        if let gpaText {
                            statPill(icon: "chart.bar", text: gpaText)
                        }
                        if let rankText {
                            statPill(icon: "person.2", text: rankText)
                        }
                    }
                }
                Spacer()
                Image(systemName: isCollapsed ? "chevron.down" : "chevron.up")
                    .font(.caption)
                    .foregroundStyle(Color.textSecondary)
            }
            .padding(TigerDuckTheme.Spacing.md)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .expandedStatus(
            !isCollapsed, label: [displayTerm, creditsText, gpaText, rankText].compactMap(\.self).joined(separator: ", "),
            action: onToggle
        )
    }

    private var creditsText: String {
        String(format: String(localized: "score_course_credits"), totalCredits.creditsText)
    }

    private var gpaText: String? {
        guard let gpa = gpaPoint?.semester.gpa else { return nil }
        let provisional = gpaPoint?.isProvisional == true ? " · " + String(localized: "score_gpa_provisional") : ""
        return String(format: "GPA %.2f", gpa) + provisional
    }

    private var rankText: String? {
        guard let classRank = gpaPoint?.semester.classRank, let deptRank = gpaPoint?.semester.deptRank else { return nil }
        return String(format: String(localized: "score_semester_ranking"), "\(deptRank)", "\(classRank)")
    }

    private var displayTerm: String {
        ScoreTermName.long(term)
    }

    private var totalCredits: Double {
        courses.reduce(0) { $0 + ($1.credits ?? 0) }
    }

    private func statPill(icon: String, text: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.caption2)
            Text(text)
                .font(TigerDuckTheme.Typography.caption2)
        }
        .foregroundStyle(Color.textSecondary)
    }
}
