import SwiftUI
import TigerDuckCore

struct MoodleMemberCommonCourses: View {
    let terms: [MoodleCommonTerm]
    let policy: VisualStylePolicy

    @State private var opened: OpenedCourse?

    var body: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.sm) {
            Text(String(localized: "course_member_common_courses"))
                .font(TigerDuckTheme.Typography.headline)
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            ForEach(terms) { term in
                Text(term.term.map(AcademicTerm.label(of:)) ?? String(localized: "course_member_common_courses_other"))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.textSecondary)
                    .padding(.horizontal, TigerDuckTheme.Spacing.xs)
                    .padding(.top, TigerDuckTheme.Spacing.xs)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(Array(term.courses.enumerated()), id: \.element.id) { index, course in
                        if index > 0 {
                            Divider().padding(.leading, CourseListRow.textInset)
                        }
                        let row = CourseListRow(
                            color: TigerDuckTheme.courseColor(for: course.colorKey), title: course.name, details: course.details
                        )
                        if let semester = term.term, let courseNo = course.courseNo {
                            Button { opened = OpenedCourse(courseNo, named: course.name, in: semester) } label: { row.contentShape(.rect) }
                                .buttonStyle(.plain)
                        } else {
                            row
                        }
                    }
                }
                .presetCard(policy: policy)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .courseDetailSheet($opened)
    }
}
