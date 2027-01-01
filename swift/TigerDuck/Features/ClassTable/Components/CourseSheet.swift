import SwiftUI

struct CourseSheet<Rows: View, Other: View>: View {
    let courseName: String
    let policy: VisualStylePolicy
    @Binding var path: [MoodleCourseRoute]
    @Binding var moodle: MoodleCourseStore?
    let courseKey: String
    let loadStore: (SignIn) -> MoodleCourseStore?
    @ViewBuilder let rows: Rows
    @ViewBuilder let nonMoodlePage: (MoodleCourseRoute) -> Other

    @State private var attempt = 0
    #if os(iOS)
    @State private var detent: PresentationDetent = .medium
    #endif

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                CourseDetailStack {
                    rows
                } below: {
                    if let moodle { MoodleCourseSection(store: moodle, policy: policy) }
                }
                .padding(.top, TigerDuckTheme.Spacing.xl)
                .padding(.bottom, TigerDuckTheme.Spacing.lg)
                .moodleSectionRefresh(moodle)
            }
            .background(Color.backgroundPrimary)
            .expandableCardHost()
            .moodleLinkOpening()
            #if os(iOS)
            .courseDetailRootBar()
            .flickClosesSheet(at: detent)
            #endif
            .navigationDestination(for: MoodleCourseRoute.self) { route in
                switch route {
                case .syllabus, .sharedAssignment:
                    nonMoodlePage(route)
                default:
                    if let moodle {
                        CourseMoodleDestination(route: route, store: moodle, courseName: courseName, path: $path)
                            .moodleLinkOpening()
                    }
                }
            }
        }
        .toastHost()
        .task(id: storeKey) { [storeKey] in moodle = loadStore(storeKey.signIn) }
        .onChange(of: AccountSession.school.currentSignIn) { path = [] }
        .onChange(of: AppDataRevision.current) {
            if let moodle { moodle.assignments.reload() } else { attempt += 1 }
        }
        #if os(iOS)
        .flickableDetents(selection: $detent)
        .onChange(of: path) { _, path in
            if !path.isEmpty { detent = .large }
        }
        #endif
    }

    private var storeKey: MoodleStoreKey {
        MoodleStoreKey(course: courseKey, attempt: attempt, signIn: AccountSession.school.currentSignIn)
    }
}

struct MoodleStoreKey: Equatable {
    let course: String
    let attempt: Int
    let signIn: SignIn
}
