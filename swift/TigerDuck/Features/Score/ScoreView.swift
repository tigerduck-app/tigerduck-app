import SwiftUI

struct ScoreView: View {
    var embedded = false

    @Environment(AppEnvironment.self) private var app
    @State private var viewModel = ScoreViewModel()
    @State private var selectedCourse: CourseGrade?
    @State private var pull = PullRefresh()

    var body: some View {
        if embedded {
            content
                .onAppear { viewModel.load(authService: app.authService) }
                .onChange(of: app.authService.session.currentSignIn) { viewModel.load(authService: app.authService) }
        } else {
            NavigationStack { content }
                .onAppear { viewModel.load(authService: app.authService) }
                .onChange(of: app.authService.session.currentSignIn) { viewModel.load(authService: app.authService) }
        }
    }

    private var content: some View {
        ScrollView {
            VStack(spacing: TigerDuckTheme.Spacing.lg) {
                if let reauthError = app.authService.reauthErrorMessage {
                    NTUSTReauthErrorBanner(
                        message: reauthError,
                        onRetry: {
                            app.authService.clearReauthError()
                            app.router.presentNTUSTLogin()
                        },
                        onDismiss: { app.authService.clearReauthError() }
                    )
                }

                switch pageAccessState {
                case .loginRequired:
                    LoginRequiredView(
                        layout: .page,
                        title: String(localized: "common_not_signed_in"),
                        message: String(localized: "score_sign_in_required_message"),
                        onPrimary: { app.router.presentNTUSTLogin() }
                    )
                case .empty:
                    EmptyStateView(
                        icon: "doc.text.magnifyingglass",
                        title: String(localized: "score_empty_title"),
                        message: String(localized: "score_empty_pull_to_refresh")
                    )
                    .padding(.vertical, TigerDuckTheme.Spacing.xxl)
                case .content:
                    ScoreTranscript(viewModel: viewModel, policy: app.preferences.visualStylePolicy) { selectedCourse = $0 }
                }
            }
            .padding(.top, TigerDuckTheme.Spacing.md)
            .padding(.bottom, TigerDuckTheme.Spacing.xxl)
        }
        .scrollIndicators(.hidden)
        .background(Color.backgroundPrimary)
        .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        .pageHeading(String(localized: "feature_score"))
        .toolbar { toolbar }
        .pullToRefresh(pull) {
            await viewModel.triggerRefresh(authService: app.authService).value
            await viewModel.refreshing.wait(until: { !$0 })
        }
        .onChange(of: viewModel.cachedAt, initial: true) {
            InboxStore.shared.setRead(true, for: app.authService.session.currentSignIn, where: \.isTermGrade)
        }
        .refreshesScoresOnceOnline(viewModel, authService: app.authService)
        .onChange(of: app.authService.session.currentSignIn) { selectedCourse = nil }
        .queuedSheet(item: $selectedCourse) { course in
            let signIn = app.authService.session.currentSignIn
            ScoreCourseDetailSheet(
                course: viewModel.current(course), policy: app.preferences.visualStylePolicy,
                pickGrade: { viewModel.pickGrade($0, for: course, signIn: signIn) },
                lookUp: { await SchoolRefresh.listedCourse(semester: $0, courseNo: $1, for: signIn) },
                loadStore: {
                    CourseMoodleDestination.store(
                        idnumber: course.term + course.code, courseNo: course.code, authService: app.authService, signIn: $0
                    )
                }
            )
            .linkRouting()
        }
    }

    private var pageAccessState: NTUSTProtectedAccessState {
        NTUSTProtectedAccessState(signedIn: app.authService.hasStoredCredentials, isEmpty: !viewModel.hasContent)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        HeaderToolbarItem {
            SyncStatusDot(servers: ServerKind.transcriptSources, lastSynced: .at(viewModel.cachedAt), pull: pull)
        }
        HeaderToolbarItem { GradeScaleButton() }
        if !app.authService.session.currentSignIn.isDemo {
            HeaderToolbarItem { OpenInBrowserMenu(url: SchoolWeb.transcriptPage) }
        }
    }
}

struct ScoreTranscript: View {
    let viewModel: ScoreViewModel
    let policy: VisualStylePolicy
    let onCourseTap: (CourseGrade) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        CreditSummaryBento(summary: viewModel.report.currentCredits, policy: policy)

        RankingsTrendCard(
            points: viewModel.gpaTrend,
            scope: Binding(
                get: { viewModel.rankingScope },
                set: { viewModel.rankingScope = $0 }
            ),
            policy: policy
        )

        LazyVStack(spacing: TigerDuckTheme.Spacing.md) {
            ForEach(viewModel.groupedCourses, id: \.term) { group in
                SemesterSection(
                    term: group.term,
                    courses: group.courses,
                    gpaPoint: viewModel.gpaPoint(for: group.term),
                    isCollapsed: viewModel.isCollapsed(term: group.term),
                    policy: policy,
                    onToggle: {
                        withAnimation(reduceMotion ? nil : .smoothSpring) {
                            viewModel.toggleCollapse(term: group.term)
                        }
                    },
                    pickGrade: { viewModel.pickGrade($0, for: $1, signIn: AccountSession.school.currentSignIn) },
                    onCourseTap: onCourseTap
                )
            }
        }
    }
}
