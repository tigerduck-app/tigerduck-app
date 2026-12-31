import SwiftUI

struct EmptyClassroomView: View {
    var embedded = false

    @Environment(AppEnvironment.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel = EmptyClassroomViewModel()
    @State private var wasInBackground = false
    @State private var pull = PullRefresh()

    var body: some View {
        if embedded {
            content
        } else {
            NavigationStack { content }
        }
    }

    private var content: some View {
        let access = NTUSTProtectedAccessState(signedIn: app.authService.hasStoredCredentials, isEmpty: false)
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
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
                switch access {
                case .loginRequired:
                    LoginRequiredView(
                        layout: .page,
                        title: String(localized: "common_not_signed_in"),
                        message: String(localized: "common_sign_in_required_feature"),
                        onPrimary: { app.router.presentNTUSTLogin() }
                    )
                case .content, .empty:
                    EmptyClassroomContent(
                        viewModel: viewModel,
                        policy: app.preferences.visualStylePolicy,
                        onRoom: { viewModel.open(room: $0) }
                    )
                }
            }
            .padding(.bottom, TigerDuckTheme.Spacing.xxl)
        }
        .scrollIndicators(.hidden)
        .background(Color.backgroundPrimary)
        .loadingReveal()
        .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        .pageHeading(String(localized: "feature_empty_classroom"))
        .toolbar {
            EmptyClassroomToolbar(
                viewModel: viewModel, showsStatus: access != .loginRequired,
                showsBrowser: !app.authService.session.currentSignIn.isDemo,
                pull: pull
            )
        }
        .pullToRefresh(pull) { await viewModel.refresh() }
        .queuedSheet(item: openRoom) { room in
            EmptyClassroomContent.sheet(for: room, viewModel: viewModel, policy: app.preferences.visualStylePolicy)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        .onAppear {
            viewModel.connect(app.authService)
            viewModel.appear()
        }
        .onDisappear { viewModel.disappear() }
        // A glance at Control Center goes inactive and back; only a stay in the background lets
        // the day's rooms age.
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { wasInBackground = true }
            guard phase == .active, wasInBackground else { return }
            wasInBackground = false
            viewModel.returnToApp()
        }
        .onChange(of: app.authService.session.currentSignIn) { viewModel.accountChanged() }
        .onChange(of: app.authService.hasStoredCredentials) { viewModel.accountChanged() }
        .onChange(of: AppDataRevision.current) {
            viewModel.storesDidChange()
        }
    }

    private var openRoom: Binding<RoomUsage?> {
        let room = viewModel.openRoom
        return Binding(get: { room }, set: { if $0 == nil { viewModel.closeRoom() } })
    }
}

struct EmptyClassroomToolbar: ToolbarContent {
    let viewModel: EmptyClassroomViewModel
    let showsStatus: Bool
    let showsBrowser: Bool
    var pull: PullRefresh? = nil

    var body: some ToolbarContent {
        if showsStatus {
            HeaderToolbarItem {
                SyncStatusDot(
                    status: viewModel.siteStatus,
                    label: String(localized: "feature_empty_classroom"),
                    icon: AppFeature.emptyClassroom.iconName,
                    text: SyncStatusDot.statusText(viewModel.siteStatus),
                    isLoading: viewModel.isReading,
                    lastSynced: viewModel.syncedAt.map { SyncStatusDot.LastSynced.at($0) } ?? .hidden,
                    pull: pull
                )
            }
        }
        if showsBrowser {
            HeaderToolbarItem { OpenInBrowserMenu(url: SchoolWeb.classroomUsagePage) }
        }
    }
}

struct EmptyClassroomContent: View {
    let viewModel: EmptyClassroomViewModel
    let policy: VisualStylePolicy
    let onRoom: (RoomUsage) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ClassroomTimeBar(
                days: viewModel.days,
                selectedDay: viewModel.selectedDay,
                period: viewModel.selectedPeriod,
                policy: policy,
                label: viewModel.dayLabel(_:spoken:),
                onSelect: viewModel.select(day:)
            )
            .padding(.horizontal, TigerDuckTheme.Spacing.lg)
            .padding(.top, TigerDuckTheme.Spacing.md)
            PeriodChipRow(
                selected: viewModel.selectedPeriod,
                current: viewModel.currentPeriod,
                ended: viewModel.endedPeriods,
                policy: policy,
                onSelect: viewModel.select(period:)
            )
            .padding(.top, TigerDuckTheme.Spacing.md)
            dayContent
        }
    }

    @ViewBuilder
    private var dayContent: some View {
        switch viewModel.content {
        case .loading:
            ClassroomSkeleton(policy: policy)
                .padding(.horizontal, TigerDuckTheme.Spacing.lg)
                .padding(.top, TigerDuckTheme.Spacing.xl)
        case .failed(let offline):
            failure(offline: offline)
                .padding(.horizontal, TigerDuckTheme.Spacing.lg)
                .padding(.top, TigerDuckTheme.Spacing.xl)
        case .noData:
            dayOffCard(title: String(localized: "empty_classroom_no_data"))
        case .holiday(let name):
            dayOffCard(title: name)
        case .rooms:
            VStack(alignment: .leading, spacing: 0) { rooms }.revealsAfterLoading()
        }
    }

    private func failure(offline: Bool) -> some View {
        LoadFailureView(
            title: String(localized: "empty_classroom_load_failed"), isOffline: offline, onRetry: viewModel.retry
        )
        .presetCard(policy: policy)
    }

    private func dayOffCard(title: String) -> some View {
        ClassroomStateCard(title: title, policy: policy) {
            if let next = viewModel.nextTeachingDay {
                NextTeachingDayButton(day: next, onSelect: viewModel.select(day:))
            }
        }
        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
        .padding(.top, TigerDuckTheme.Spacing.xl)
    }

    @ViewBuilder
    private var rooms: some View {
        let isComplete = viewModel.usage?.isComplete == true
        if isComplete || viewModel.isReading, let suggestion = viewModel.suggestion {
            SuggestionSection(
                suggestion: suggestion,
                ended: viewModel.endedPeriods,
                policy: policy,
                onRoom: onRoom
            )
            .redacted(reason: isComplete ? [] : .placeholder)
            .disabled(!isComplete)
            .accessibilityHidden(!isComplete)
            .padding(.horizontal, TigerDuckTheme.Spacing.lg)
            .padding(.top, TigerDuckTheme.Spacing.xl)
        }
        if let directory = viewModel.directory, let shown = viewModel.shownBuilding(in: directory) {
            let period = viewModel.selectedPeriod
            BuildingSection(
                directory: directory,
                shown: shown,
                period: period,
                ended: viewModel.endedPeriods,
                policy: policy,
                name: viewModel.buildingName,
                onPick: viewModel.buildings.pick,
                onMove: { viewModel.buildings.move(in: directory.buildings.map(\.code), from: $0, to: $1) },
                onNextPeriod: period + 1 < EmptyClassroomSchedule.periodIDs.count
                    ? { viewModel.select(period: period + 1) }
                    : nil,
                onRoom: onRoom
            ) {
                if viewModel.isReading {
                    ClassroomSkeleton(policy: policy)
                } else {
                    failure(offline: viewModel.loader.isOffline)
                }
            }
            .padding(.top, TigerDuckTheme.Spacing.xxl)
        }
    }

    private static func place(of room: RoomUsage, viewModel: EmptyClassroomViewModel) -> String {
        guard let place = RoomPlace(room: room.room) else { return room.room }
        return "\(viewModel.buildingName(place.building)) \(place.floorLabel)"
    }

    static func sheet(for room: RoomUsage, viewModel: EmptyClassroomViewModel, policy: VisualStylePolicy) -> RoomDaySheet {
        RoomDaySheet(
            room: room,
            place: place(of: room, viewModel: viewModel),
            day: viewModel.selectedDay,
            period: viewModel.selectedPeriod,
            ended: viewModel.endedPeriods,
            nowPeriod: viewModel.currentPeriod,
            policy: policy
        )
    }
}
