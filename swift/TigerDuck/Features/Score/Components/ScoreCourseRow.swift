import SwiftUI

struct ScoreCourseRow: View {
    let course: CourseGrade
    let pickGrade: (ManualGrade?) -> Void
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            details
            if course.status == .pending {
                ManualGradeMenu(course: course, pick: pickGrade, showsIndicator: false) {
                    GradeChip(course: course)
                        .padding(.vertical, TigerDuckTheme.Spacing.sm)
                        .padding(.trailing, TigerDuckTheme.Spacing.md)
                        .contentShape(.rect)
                }
            }
        }
    }

    private var details: some View {
        Button(action: onTap) {
            HStack(alignment: .center, spacing: TigerDuckTheme.Spacing.md) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: TigerDuckTheme.Spacing.xs) {
                        Text(course.name)
                            .font(TigerDuckTheme.Typography.body.weight(.semibold))
                            .foregroundStyle(Color.textPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if course.distanceLearning {
                            Image(systemName: "dot.radiowaves.left.and.right")
                                .font(.caption2)
                                .foregroundStyle(TigerDuckTheme.Tint.skyBlue)
                        }
                    }

                    HStack(spacing: TigerDuckTheme.Spacing.xs) {
                        Text(course.code)
                            .font(TigerDuckTheme.Typography.caption.monospaced())
                            .foregroundStyle(Color.textSecondary)
                        Text("·")
                            .foregroundStyle(Color.textSecondary)
                        if let credits = course.credits {
                            Text(String(format: String(localized: "score_course_credits"), credits.creditsText))
                                .font(TigerDuckTheme.Typography.caption)
                                .foregroundStyle(Color.textSecondary)
                        } else {
                            Text("—")
                                .font(TigerDuckTheme.Typography.caption)
                                .foregroundStyle(Color.textSecondary)
                        }
                        CreditTypeBadge(creditType: course.creditType)
                        if let dim = course.geDimension {
                            Text(dim)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.textPrimary.opacity(0.08), in: Capsule())
                                .foregroundStyle(Color.textSecondary)
                        }
                    }
                }
                Spacer()
                if course.status != .pending { GradeChip(course: course) }
            }
            .padding(.vertical, TigerDuckTheme.Spacing.sm)
            .padding(.horizontal, TigerDuckTheme.Spacing.md)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct GradeChip: View {
    let course: CourseGrade

    var body: some View {
        let color = ScoreColor.of(course)
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.caption2)
            }
            Text(course.shownGrade)
                .font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
        .frame(minWidth: 64, alignment: .trailing)
    }

    private var icon: String? {
        switch course.status {
        case .pending: "hourglass"
        case .withdrew: "xmark.circle"
        case .exempted: "checkmark.seal"
        case .passed: course.isPassStatusPassed ? "checkmark" : "xmark"
        case .graded, .unknown: nil
        }
    }
}
