import SwiftUI

struct InboxView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var pull = PullRefresh()
    @State private var unreadOnly = false
    @State private var isFirstLoad = false
    @State private var opening: InboxItem.Content?
    @State private var announcement: InboxAnnouncement?
    @State private var assignment: MoodleAssignmentPage?
    @State private var feature: AppFeature?
    @State private var penPals: PenPalsPage?
    @State private var pictures = PenPalPictures()

    private let store = InboxStore.shared

    init(opening: InboxItem.Content? = nil) {
        _opening = State(initialValue: opening)
    }

    private var signIn: SignIn { app.authService.session.currentSignIn }
    private var shown: [InboxItem] { unreadOnly ? store.items.filter { !$0.isRead } : store.items }

    var body: some View {
        let customNames = CourseStore.shared.loadCourseCustomNamesFlat()
        List {
            if shown.isEmpty {
                emptyRow
            } else {
                ForEach(shown) { item in row(item, customNames: customNames) }
            }
        }
        .listStyle(.plain)
        .revealsNewItems(store.items.map(\.id), in: unreadOnly)
        .environment(\.defaultMinListRowHeight, 0)
        .rowsSwipeRight()
        .scrollContentBackground(.hidden)
        .background(Color.backgroundPrimary)
        .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        .pageHeading(String(localized: "inbox_title"))
        .toolbar { toolbar }
        .pullToRefresh(pull) { await InboxRefresh.pull(auth: app.authService, for: await app.authService.session.startingSignIn) }
        .task {
            isFirstLoad = store.document.lastRead(of: .moodleNotifications) == nil
            await InboxRefresh.run(auth: app.authService, for: await app.authService.session.startingSignIn)
            isFirstLoad = false
        }
        .task(id: scenePhase) {
            if scenePhase == .active { await InboxNotifier.removeDelivered() }
        }
        .task(id: signIn) { await pictures.connect(app.authService, for: signIn) }
        .onAppear { InboxNotifier.isPageShown = true }
        .onDidAppear { openLinked() }
        .onDisappear { InboxNotifier.isPageShown = false }
        .navigationDestination(item: $announcement) { InboxAnnouncementView(announcement: $0) }
        .moodleAssignmentDestination($assignment, signIn: signIn, preferences: app.preferences)
        .navigationDestination(item: $feature) { HomeFeatureDestination(feature: $0) }
        .navigationDestination(item: $penPals) { PenPalsPageView(page: $0, signIn: signIn, pictures: pictures) }
    }

    @ViewBuilder
    private var emptyRow: some View {
        if isFirstLoad, store.items.isEmpty {
            LoadingSkeleton(layout: .cards(), policy: app.preferences.visualStylePolicy).centeredListRow()
        } else {
            EmptyStateView(
                icon: "bell",
                title: unreadOnly ? String(localized: "inbox_no_unread_title") : String(localized: "inbox_empty_title")
            )
            .frame(height: 200)
            .centeredListRow()
        }
    }

    private func row(_ item: InboxItem, customNames: [String: String]) -> some View {
        Button { open(item) } label: {
            InboxRow(item: item, customNames: customNames, policy: app.preferences.visualStylePolicy)
                .revealsWhenNew(item.id)
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(
            top: TigerDuckTheme.Spacing.xs, leading: TigerDuckTheme.Spacing.lg,
            bottom: TigerDuckTheme.Spacing.xs, trailing: TigerDuckTheme.Spacing.lg
        ))
        .swipeActions(edge: .leading) {
            Button { setRead(!item.isRead, item) } label: {
                Label(
                    item.isRead ? String(localized: "inbox_mark_as_unread_action") : String(localized: "inbox_mark_as_read_action"),
                    systemImage: item.isRead ? "envelope.badge" : "envelope.open"
                )
                .labelStyle(.iconOnly)
            }
            .tint(app.preferences.accentColor)
        }
    }

    private func setRead(_ isRead: Bool, _ item: InboxItem) {
        store.setRead(isRead, for: signIn) { $0.id == item.id }
    }

    private func openLinked() {
        defer { opening = nil }
        if let item = store.items.first(where: { $0.content == opening }) { open(item) }
    }

    private func open(_ item: InboxItem) {
        setRead(true, item)
        switch item.content {
        case .announcement(let discussionId):
            guard let course = item.course, let store = CourseMoodleDestination.store(
                courseId: course.moodleId, authService: app.authService, signIn: signIn
            ) else { return }
            announcement = InboxAnnouncement(discussionId: discussionId, store: store)
        case .assignment(let id, let cmId): openAssignment(id, cmId: cmId, in: item.course)
        case .graded(let id, let cmId): openAssignment(id, cmId: cmId, in: item.course, atGrade: true)
        case .termGrade: feature = .gpa
        case .penPalRequest: penPals = .requests
        case .penPalPaired(let id):
            penPals = .penPal(id, among: ImportedClassTableStore.shared.people)
            if penPals == nil { feature = .penPals }
        }
    }

    /// The assignments may not hold one of this term yet that a check found while the app was closed.
    private func openAssignment(_ id: Int, cmId: Int, in course: InboxItem.Course?, atGrade: Bool = false) {
        let isWanted = { (assignment: AssignmentStore.Assignment) in assignment.assignmentId == String(id) }
        if let listed = AssignmentStore.shared.loadAssignments().first(where: isWanted) { return open(listed, atGrade: atGrade) }
        let isOfThisTerm = course.map { store.document.courses[$0.moodleId] != nil } ?? false
        Task { [signIn] in
            if isOfThisTerm {
                let fetched = await SchoolRefresh.assignments(authService: app.authService, for: signIn).first(where: isWanted)
                guard signIn.isCurrent, InboxNotifier.isPageShown else { return }
                if let fetched { return open(fetched, atGrade: atGrade) }
            }
            await openURL(MoodlePage.module("assign", cmid: cmId))
        }
    }

    private func open(_ listed: AssignmentStore.Assignment, atGrade: Bool) {
        MoodleAssignmentPage.open(listed, atGrade: atGrade, authService: app.authService, openURL: openURL) { assignment = $0 }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        HeaderToolbarItem {
            SyncStatusDot(servers: [.moodle], lastSynced: .at(store.document.lastRead(of: .moodleNotifications)), pull: pull)
        }
        HeaderToolbarItem {
            HeaderUnreadFilter(
                unreadOnly: $unreadOnly,
                accessibilityLabel: String(localized: "inbox_show_unread_only_action"),
                markAllReadTitle: String(localized: "inbox_mark_all_read_action"),
                markAllRead: store.hasUnread ? { store.setRead(true, for: signIn) { _ in true } } : nil
            )
        }
    }
}
