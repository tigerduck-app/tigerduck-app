import Defaults
import SwiftUI
import TigerDuckCore

struct ClassTableView: View {
    var embedded = false

    @Environment(AppEnvironment.self) private var app
    @State private var viewModel = ClassTableViewModel(
        isClassDay: { SchoolCalendar.isClassDay($0) }
    )
    @State private var export = ClassTableExportState()
    @State private var codeModel: PenPalCodeModel?
    @State private var scrollPosition = ScrollPosition(edge: .top)
    @State private var scroll = ScrollState()
    @State private var tableSwitches = 0
    @State private var pull = PullRefresh()
    private var pinsTodayCourses: Bool { ScheduleDisplay.shared.isOn(.pinToday) }

    var body: some View {
        if embedded {
            content
                .onAppear(perform: start)
                .onChange(of: viewModel.currentSemester) { _, _ in
                    Task { await viewModel.loader.refreshSelectedSemester(authService: app.authService) }
                }
        } else {
            NavigationStack { content }
                .onAppear(perform: start)
                .onChange(of: viewModel.currentSemester) { _, _ in
                    Task { await viewModel.loader.refreshSelectedSemester(authService: app.authService) }
                }
        }
    }

    private func start() {
        viewModel.loader.load()
        viewModel.loader.refreshMissingClassrooms(authService: app.authService)
        viewModel.editor.sync = .live(app)
        Task { await viewModel.loader.warmCachesIfNeeded(authService: app.authService) }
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
                            message: String(localized: "class_table_sign_in_required_message"),
                            onPrimary: { app.router.presentNTUSTLogin() }
                        )
                    case .empty:
                        VStack(spacing: TigerDuckTheme.Spacing.lg) {
                            if pinsTodayCourses, !viewModel.todayCourses.isEmpty {
                                todayCoursesSection
                            }
                            ClassTableSemesterBar(viewModel: viewModel)
                            EmptyStateView(
                                icon: "book.closed",
                                title: String(localized: "home_time_slider_no_courses"),
                                message: viewModel.shownPerson == nil
                                    ? String(localized: "class_table_empty_message")
                                    : String(localized: "class_table_import_lookup_failed")
                            )
                            .padding(.vertical, TigerDuckTheme.Spacing.xxl)
                        }
                    case .content:
                        authenticatedContent
                    }
                }
                .padding(.top, TigerDuckTheme.Spacing.md)
                .padding(.bottom, TigerDuckTheme.Spacing.xxl)
            }
            .scrollIndicators(.hidden)
            .scrollPosition($scrollPosition)
            .onScrollGeometryChange(for: ScrollGeometry.self) { $0 } action: { _, geometry in
                scroll.geometry = geometry
            }
            .pullToRefresh(pull) {
                let signIn = app.authService.session.currentSignIn
                guard viewModel.shownPerson == nil else {
                    await viewModel.refreshShownPerson(for: signIn) { await SchoolRefresh.penPalsRead(for: signIn) }
                    return
                }
                SchoolRefresh.penPals(for: signIn)
                let refresh = viewModel.loader.triggerRefresh(authService: app.authService)
                Task { await SchoolRefresh.courseChanges(for: signIn) }
                if Defaults[.cloudSyncEnabled] {
                    Task { await app.fullSync.sync() }
                }
                await refresh?.value
            }
            .background(Color.backgroundPrimary)
            .background {
                TimelineView(.everyMinute) { _ in
                    let _ = AppClockState.shared.version
                    let now = AppClock.now()
                    Color.clear.onChange(of: TaipeiTime.dayKey(for: now)) {
                        viewModel.followCurrentSemesterIfUnpicked()
                        viewModel.refreshClubs(now: now)
                    }
                }
            }
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
            .pageHeading(String(localized: "feature_class_table"))
            .toolbar { toolbar }
            .pageMenu(.classTable)
            .onChange(of: viewModel.shownTable) { _, _ in
                tableSwitches += 1
                viewModel.showShownTable()
            }
            .onChange(of: app.authService.session.currentSignIn) { _, _ in
                viewModel.editor.closeDialogs()
            }
            .modifier(ClassTableEditDialogs(viewModel: viewModel, editor: viewModel.editor))
            .classTableExportSheets($export)
            .modifier(ClassTablePersonDialogs(people: viewModel.people))
            .penPalCodeSheet(model: $codeModel, signIn: app.authService.session.currentSignIn)
    }

    private var pageAccessState: NTUSTProtectedAccessState {
        if viewModel.shownPerson != nil { return viewModel.hasGrid ? .content : .empty }
        return NTUSTProtectedAccessState(signedIn: app.authService.hasStoredCredentials, isEmpty: !viewModel.hasGrid)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if pageAccessState != .loginRequired {
            HeaderToolbarItem {
                SyncStatusDot(servers: ServerKind.classTableSources, lastSynced: .schoolData, pull: pull)
            }
            HeaderToolbarItem {
                ClassTableHeaderMenu(
                    viewModel: viewModel, canExportPicture: !viewModel.courses.isEmpty,
                    export: $export, codeModel: $codeModel
                )
            }
        }
    }

    private var authenticatedContent: some View {
        VStack(spacing: TigerDuckTheme.Spacing.lg) {
            if pinsTodayCourses, !viewModel.todayCourses.isEmpty {
                todayCoursesSection
            }
            ClassTableSemesterBar(viewModel: viewModel)

            TimetableGridView(viewModel: viewModel, switchCount: tableSwitches, onSwitch: keepRowsInPlace)
                .environment(app.preferences)
        }
    }

    private func keepRowsInPlace(before: TimetableRowTops, after: TimetableRowTops) {
        guard let geometry = scroll.geometry else { return }
        let top = geometry.contentInsets.top
        guard geometry.contentOffset.y + top > 0 else { return }
        let shift = TimetableRowTops.shift(from: before, to: after, visibleTop: top)
        guard shift != 0 else { return }
        // `scrollTo(y:)` counts from the top inset, which `contentOffset` does not.
        scrollPosition.scrollTo(y: max(0, geometry.contentOffset.y + top + shift))
    }

    private var todayCoursesSection: some View {
        VStack(spacing: TigerDuckTheme.Spacing.sm) {
            SectionHeader(title: String(localized: "home_section_today_courses"))
            TodayCourseCarousel(
                courses: viewModel.todayCourses,
                hasAssignment: viewModel.hasAssignment,
                showProgress: false,
                ongoing: viewModel.ongoingCourses,
                changes: viewModel.grid.courseChanges,
                onSelect: { viewModel.selection.select(today: $0, now: AppClock.now()) },
                onSelectOngoing: { info in
                    viewModel.selectOngoing(info)
                }
            )
        }
    }
}

private final class ScrollState {
    var geometry: ScrollGeometry?
}
