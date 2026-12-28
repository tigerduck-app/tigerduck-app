import SwiftUI

/// A course whose details open from a page that only names it: the one held here, or else the
/// school's, looked up while the sheet shows the name.
struct OpenedCourse: Identifiable {
    let course: CourseStore.Course
    fileprivate let isHeld: Bool

    var id: String { "\(course.semester)-\(course.courseNo)" }

    init(_ courseNo: String, named name: String, in semester: String) {
        let held = CourseRoster.held(courseNo, semester: semester)
        course = held ?? CourseStore.Course(courseNo: courseNo, courseName: name, semester: semester)
        course.moodleIdNumber = course.moodleIdNumber ?? semester + courseNo
        isHeld = held != nil
    }
}

extension View {
    func courseDetailSheet(_ opened: Binding<OpenedCourse?>) -> some View {
        queuedSheet(item: opened) { course in
            OpenedCourseDetail(course: course.course, isHeld: course.isHeld)
                #if os(iOS)
                .linkRouting()
                #else
                .frame(width: 560, height: 620)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(String(localized: "action_close")) { opened.wrappedValue = nil }
                    }
                }
                #endif
        }
    }
}

private struct OpenedCourseDetail: View {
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
