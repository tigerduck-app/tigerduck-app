import SwiftUI
import TigerDuckCore

struct ScoreCourseDetailSheet: View {
    let course: CourseGrade
    let policy: VisualStylePolicy
    var courses: CourseStore = .shared
    var withdrawn: WithdrawnCourseStore = .shared
    var pickGrade: (ManualGrade?) -> Void = { _ in }
    var lookUp: (_ semester: String, _ courseNo: String) async -> CourseStore.Course? = { _, _ in nil }

    @State private var rosterCourse: CourseRoster?
    @State private var isLookingUp = true
    @State private var detent: PresentationDetent = .medium

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.lg) {
                headerCard
                infoRows
                if rosterCourse == nil {
                    if isLookingUp {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        unavailableCard
                    }
                }
                if !course.remark.isEmpty {
                    remarkSection
                }
            }
            .padding(.top, TigerDuckTheme.Spacing.xl)
            .padding(.bottom, TigerDuckTheme.Spacing.lg)
        }
        .background(Color.backgroundPrimary)
        .flickClosesSheet(at: detent)
        .toastHost()
        .flickableDetents(selection: $detent)
        .task { await resolveRosterCourse() }
    }

    private var headerCard: some View {
        HStack(alignment: .center, spacing: TigerDuckTheme.Spacing.md) {
            VStack(alignment: .leading, spacing: 4) {
                Text(course.name)
                    .font(TigerDuckTheme.Typography.title)
                    .foregroundStyle(Color.textPrimary)
                Text(displayTerm)
                    .font(TigerDuckTheme.Typography.caption)
                    .foregroundStyle(Color.textSecondary)
            }
            Spacer()
            ManualGradeMenu(course: course, pick: pickGrade) {
                Text(gradeDisplay)
                    .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(gradeColor)
            }
        }
        .padding(TigerDuckTheme.Spacing.md)
        .presetCard(policy: policy)
        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
    }

    private var infoRows: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.md) {
            if let rosterCourse {
                CopyableDetailRow.instructor(rosterCourse.instructor)
            }
            CopyableDetailRow.code(course.code)
            DetailInfoRow(
                label: String(localized: "course_detail_credits_label"), value: course.credits.map(\.creditsText) ?? "—"
            )
            if let rosterCourse {
                if rosterCourse.maxCount > 0 {
                    DetailInfoRow(
                        label: String(localized: "score_course_detail_enrollment_label"),
                        value: "\(rosterCourse.enrolledCount) / \(rosterCourse.maxCount)"
                    )
                }
                CopyableDetailRow.location(rosterCourse.classroom)
                let scheduleCode = rosterCourse.scheduleCode
                if !scheduleCode.isEmpty {
                    DetailInfoRow(label: String(localized: "score_course_detail_schedule_label"), value: scheduleCode)
                }
            }
        }
        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
    }

    private var unavailableCard: some View {
        HStack(spacing: TigerDuckTheme.Spacing.sm) {
            Image(systemName: "tray")
                .foregroundStyle(Color.textSecondary)
            Text(String(localized: "course_detail_no_roster"))
                .font(TigerDuckTheme.Typography.caption)
                .foregroundStyle(Color.textSecondary)
            Spacer()
        }
        .padding(TigerDuckTheme.Spacing.md)
        .presetCard(policy: policy)
        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
    }

    private var remarkSection: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.sm) {
            SectionHeader(title: String(localized: "score_info_note"))
                .padding(.horizontal, TigerDuckTheme.Spacing.lg)
            Text(course.remark)
                .font(TigerDuckTheme.Typography.body)
                .foregroundStyle(Color.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(TigerDuckTheme.Spacing.md)
                .presetCard(policy: policy)
                .padding(.horizontal, TigerDuckTheme.Spacing.lg)
        }
    }

    private func resolveRosterCourse() async {
        rosterCourse = CourseRoster.held(course.code, semester: course.term, in: courses, withdrawn: withdrawn).map(CourseRoster.init)
        if rosterCourse == nil { rosterCourse = await lookUp(course.term, course.code).map(CourseRoster.init) }
        isLookingUp = false
    }

    private var displayTerm: String {
        guard case let (year, sem)? = AcademicTerm.displayParts(of: course.term) else { return course.term }
        let label = sem == "1"
            ? String(localized: "score_semester_first")
            : sem == "2"
                ? String(localized: "score_semester_second")
                : sem
        return "\(year) \(label)"
    }

    private var gradeDisplay: String {
        switch course.status {
        case .pending:  return course.manualGrade?.label ?? String(localized: "score_grade_pending")
        case .withdrew: return String(localized: "score_grade_withdrew")
        case .exempted: return String(localized: "score_grade_exempted")
        case .passed:   return course.grade.isEmpty ? String(localized: "score_grade_passed") : course.grade
        case .graded:   return course.grade
        case .unknown:  return course.grade.orDash
        }
    }

    private var gradeColor: Color {
        switch course.status {
        case .pending:
            return course.manualGrade.map(ScoreColor.manual) ?? Color.textSecondary
        case .withdrew, .unknown:
            return Color.textSecondary
        case .exempted:
            return TigerDuckTheme.Tint.skyBlue
        case .passed:
            return course.isPassStatusPassed ? TigerDuckTheme.Tint.teal : TigerDuckTheme.Tint.red
        case .graded:
            return ScoreColor.grade(course.grade)
        }
    }
}
