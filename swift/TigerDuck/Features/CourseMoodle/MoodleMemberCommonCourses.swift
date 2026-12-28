import SwiftUI
import TigerDuckCore

struct MoodleMemberCommonCourses: View {
    let terms: [MoodleCommonTerm]
    let policy: VisualStylePolicy

    @State private var opened: OpenedCourse?

    private struct OpenedCourse: Identifiable {
        let course: CourseStore.Course
        let isHeld: Bool
        var id: String { "\(course.semester)-\(course.courseNo)" }
    }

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
                            Button { open(course, courseNo, in: semester) } label: { row.contentShape(.rect) }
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
        .sheet(item: $opened) { opened in
            CommonCourseDetail(course: opened.course, isHeld: opened.isHeld)
                #if os(iOS)
                .linkRouting()
                #else
                .frame(width: 560, height: 620)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(String(localized: "action_close")) { self.opened = nil }
                    }
                }
                #endif
        }
    }

    private func open(_ course: MoodleCommonCourse, _ courseNo: String, in semester: String) {
        let held = CourseRoster.held(courseNo, semester: semester)
        let shown = held ?? CourseStore.Course(courseNo: courseNo, courseName: course.name, semester: semester)
        shown.moodleIdNumber = shown.moodleIdNumber ?? semester + courseNo
        opened = OpenedCourse(course: shown, isHeld: held != nil)
    }
}

/// Opens with what Moodle says of a course the app does not hold, until the school's course search answers.
private struct CommonCourseDetail: View {
    @State var course: CourseStore.Course
    let isHeld: Bool

    @Environment(AppEnvironment.self) private var app

    var body: some View {
        let signIn = app.authService.session.currentSignIn
        CourseDetailSheet(
            course: course,
            assignments: course.semester == SchoolTerms.current
                ? AssignmentStore.shared.loadAssignments().unfinished(for: course.courseNo) : []
        )
        .task {
            guard !isHeld, let listed = await SchoolRefresh.listedCourse(
                semester: course.semester, courseNo: course.courseNo, for: signIn
            ) else { return }
            listed.moodleIdNumber = listed.moodleIdNumber ?? course.moodleIdNumber
            course = listed
        }
    }
}
