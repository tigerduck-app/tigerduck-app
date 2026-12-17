import SwiftUI
import UIKit

struct CalendarTabView: View {
    var embedded = false

    @Environment(AppEnvironment.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var viewModel = CalendarViewModel()
    @State private var shownAssignment: MoodleAssignmentPage?
    @State private var pull = PullRefresh()

    private var pageAccessState: NTUSTProtectedAccessState {
        NTUSTProtectedAccessState(signedIn: app.authService.hasStoredCredentials, isEmpty: false)
    }

    var body: some View {
        if embedded {
            gatedContent
        } else {
            NavigationStack { gatedContent }
        }
    }

    private var gatedContent: some View {
        content
            .onChange(of: pageAccessState, initial: true) { _, state in
                guard state != .loginRequired else { return }
                viewModel.load { MoodleCacheContext.signedIn(app.authService, for: app.authService.session.currentSignIn) }
            }
            .moodleAssignmentDestination(
                $shownAssignment, signIn: app.authService.session.currentSignIn, preferences: app.preferences
            )
    }

    private var content: some View {
        ScrollView {
                VStack(spacing: TigerDuckTheme.Spacing.lg) {
                    switch pageAccessState {
                    case .loginRequired:
                        LoginRequiredView(
                            layout: .page,
                            title: String(localized: "common_not_signed_in"),
                            message: String(localized: "common_sign_in_required_feature"),
                            onPrimary: { app.router.presentNTUSTLogin() }
                        )
                    case .empty, .content:
                        MonthCalendarView(viewModel: viewModel)

                        Divider().background(Color.textSecondary)
                            .padding(.horizontal)

                        DayEventListView(
                            date: viewModel.selectedDate,
                            events: viewModel.eventsForSelectedDate,
                            assignment: { viewModel.assignment(for: $0) },
                            onOpen: { assignment in
                                MoodleAssignmentPage.open(assignment, authService: app.authService, openURL: openURL) {
                                    shownAssignment = $0
                                }
                            }
                        )
                    }
                }
                .padding(.top, TigerDuckTheme.Spacing.md)
                .padding(.bottom, TigerDuckTheme.Spacing.xxl)
            }
            .pullToRefresh(pull) {
                await viewModel.triggerRefresh(authService: app.authService).value
            }
            .background(Color.backgroundPrimary)
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
            .pageHeading(String(localized: "feature_calendar"))
            .toolbar { toolbar }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        HeaderToolbarItem {
            SyncStatusDot(servers: [.moodle, .backend], lastSynced: .schoolData, pull: pull)
        }
        HeaderToolbarItem {
            Button {
                withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .smoothSpring) {
                    viewModel.goToToday()
                }
            } label: {
                Text(String(localized: "calendar_today"))
                    .font(.caption.weight(.semibold))
            }
            .modifier(GlassTextButtonModifier())
            // The bar offers its items less width than the glass button's padding takes.
            .fixedSize()
        }
    }
}
