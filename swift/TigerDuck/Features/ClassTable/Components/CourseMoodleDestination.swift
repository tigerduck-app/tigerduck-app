import SwiftUI
import TigerDuckCore

struct CourseMoodleDestination: View {
    let route: MoodleCourseRoute
    let store: MoodleCourseStore
    let courseName: String
    @Binding var path: [MoodleCourseRoute]

    @Environment(AppEnvironment.self) private var app
    @Environment(\.openURL) private var openURL

    var body: some View {
        switch route {
        case .announcements:
            MoodleAnnouncementsView(store: store, policy: app.preferences.visualStylePolicy) { path.append($0) }
        case .announcement(let discussion):
            MoodleAnnouncementView(store: store, discussion: discussion) { path.append($0) }
        case .materials:
            MoodleMaterialsView(store: store, policy: app.preferences.visualStylePolicy) { path.append($0) }
        case .pageText(let entry):
            MoodlePageTextView(store: store, entry: entry)
        case .grades:
            MoodleGradesView(store: store, open: openAssignment)
        case .members:
            MoodleMembersView(store: store, policy: app.preferences.visualStylePolicy) { path.append($0) }
        case .member(let member):
            MoodleMemberView(store: store, member: member)
        case .forums:
            MoodleForumsView(store: store) { path.append($0) }
        case .forum(let forum):
            MoodleForumView(store: store, forum: forum, policy: app.preferences.visualStylePolicy) { path.append($0) }
        case .discussion(let discussion, let forum):
            MoodleDiscussionView(store: store, discussion: discussion, forum: forum)
        case .assignments:
            MoodleAssignmentsView(
                store: store, policy: app.preferences.visualStylePolicy, refresh: refreshAssignments, open: openAssignment
            )
        case .assignment(let entry):
            #if os(iOS)
            MoodleAssignmentView(
                store: store, entry: entry, courseName: courseName,
                policy: app.preferences.visualStylePolicy, accent: app.preferences.accentColor,
                openCourse: { path = [] }
            )
            #else
            EmptyView()
            #endif
        case .syllabus, .sharedAssignment:
            EmptyView()
        }
    }

    private func refreshAssignments() async {
        await app.authService.session.withSignIn { await SchoolRefresh.assignments(authService: app.authService, for: $0) }
    }

    private func openAssignment(_ entry: MoodleCourseAssignments.Entry) {
        #if os(iOS)
        path.append(.assignment(entry))
        #else
        Task { await openURL(MoodlePage.module("assign", cmid: entry.record.cmId)) }
        #endif
    }

    static func store(
        idnumber: String?, courseNo: String, authService: AuthService, signIn: SignIn
    ) -> MoodleCourseStore? {
        guard let idnumber, !idnumber.isEmpty,
              let courseId = CourseLookup.moodleCourseId(idnumber: idnumber),
              let context = MoodleCacheContext.signedIn(authService, for: signIn) else { return nil }
        return store(courseId: courseId, idnumber: idnumber, courseNo: courseNo, context: context)
    }

    static func store(courseId: Int, authService: AuthService, signIn: SignIn) -> MoodleCourseStore? {
        guard let context = MoodleCacheContext.signedIn(authService, for: signIn) else { return nil }
        guard let idnumber = CourseLookup.moodleCourseIds().first(where: { $0.value == courseId })?.key else {
            return MoodleCourseStore(courseId: courseId, termCourseIds: [courseId], context: context)
        }
        return store(
            courseId: courseId, idnumber: idnumber, courseNo: CourseStore.Course.courseNoFromMoodleId(idnumber), context: context
        )
    }

    private static func store(
        courseId: Int, idnumber: String, courseNo: String, context: MoodleCacheContext
    ) -> MoodleCourseStore {
        let term = AcademicTerm.codePrefix(ofMoodleId: idnumber)
        let idMap = CourseLookup.moodleCourseIds()
        let termCourseIds = idMap
            .filter { term != nil && AcademicTerm.codePrefix(ofMoodleId: $0.key) == term }
            .map(\.value)
        return MoodleCourseStore(
            courseId: courseId,
            termCourseIds: termCourseIds,
            courseCodes: courseCodes(idnumber: idnumber, courseNo: courseNo, courseId: courseId, idMap: idMap),
            term: term,
            context: context
        )
    }

    static func courseCodes(idnumber: String, courseNo: String, courseId: Int, idMap: [String: Int]) -> [String] {
        let idnumbers = [idnumber] + idMap.filter { $0.value == courseId }.map(\.key)
        return idnumbers + idnumbers.map(CourseStore.Course.courseNoFromMoodleId) + [courseNo]
    }
}
