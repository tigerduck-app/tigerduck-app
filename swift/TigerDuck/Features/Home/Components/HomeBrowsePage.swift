import Defaults
import SwiftUI

struct HomeBrowsePage: View {
    let viewModel: HomeViewModel
    let sections: [HomeSection]
    let scrollAnchor: HomeScrollAnchor
    let onEdit: () -> Void
    let onFeatureTap: (AppFeature) -> Void
    let onOpenAssignment: (AssignmentStore.Assignment) -> Void

    @Environment(AppEnvironment.self) private var app
    @State private var pull = PullRefresh()
    @State private var inbox: InboxLink?

    var body: some View {
        List {
            if let reauthError = app.authService.reauthErrorMessage {
                NTUSTReauthErrorBanner(
                    message: reauthError,
                    onRetry: {
                        app.authService.clearReauthError()
                        app.router.presentNTUSTLogin()
                    },
                    onDismiss: { app.authService.clearReauthError() }
                )
                    .homeListRow(top: TigerDuckTheme.Spacing.lg)
            }

            ForEach(sections) { section in
                if section.type == .upcomingAssignments {
                    homeSection(section, asListRows: true)
                } else {
                    homeSection(section)
                        .homeScrollAnchor(section.id, in: scrollAnchor)
                        .homeListRow(top: TigerDuckTheme.Spacing.lg)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 0)
        .contentMargins(.bottom, TigerDuckTheme.Spacing.xxl, for: .scrollContent)
        .homeScrollTop(in: scrollAnchor)
        .animation(.listChange, value: viewModel.assignments.upcoming.map(\.assignmentId))
        .revealsNewItems(viewModel.assignments.upcoming.map(\.assignmentId), in: viewModel.assignments.filter)
        .toolbar {
            HomeToolbar(
                reminders: app.liveActivity.preferences, pull: pull,
                openInbox: app.authService.hasStoredCredentials ? { inbox = InboxLink() } : nil, onEdit: onEdit
            )
        }
        .inboxDestination($inbox, router: app.router, isSignedIn: app.authService.hasStoredCredentials) {
            InboxView(opening: $0.item)
        }
        .onChange(of: app.authService.session.currentSignIn) { inbox = nil }
        .pullToRefresh(pull) {
            InboxStore.shared.holdNews()
            defer { InboxStore.shared.releaseNews() }
            let refresh = viewModel.triggerRefresh(authService: app.authService)
            let signIn = app.authService.session.currentSignIn
            Task { await SchoolRefresh.courseChanges(for: signIn) }
            SchoolRefresh.penPals(for: signIn)
            CourseEvaluationReminder.check(auth: app.authService, for: signIn, manual: true)
            InboxRefresh.start(auth: app.authService, for: signIn, force: true)
            if Defaults[.cloudSyncEnabled] {
                Task { await app.fullSync.sync() }
            }
            await refresh.value
        }
    }

    private func homeSection(_ section: HomeSection, asListRows: Bool = false) -> some View {
        HomeSectionView(
            section: section,
            viewModel: viewModel,
            app: app,
            asListRows: asListRows,
            scrollAnchor: scrollAnchor,
            onFeatureTap: onFeatureTap,
            onOpenAssignment: onOpenAssignment
        )
    }
}
