#if os(iOS)
import SwiftUI

///
struct SchoolMailView: View {
    var embedded: Bool = false

    @Environment(AppEnvironment.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel = MailListViewModel()
    @State private var rowActions = MailRowActions()
    @State private var showLoginSheet = false
    @State private var openMessage = SignInBound<MailMessageRoute?>(empty: nil)
    @State private var compose: MailComposeContext?
    @State private var search = SearchReveal()
    @State private var isOnScreen = false
    @State private var pull = PullRefresh()
    @FocusState private var isSearchFocused: Bool
    private let account = MailAccountManager.shared
    private let sendHold = MailSendHold.shared

    var body: some View {
        Group {
            if embedded {
                content
            } else {
                NavigationStack { content }
            }
        }
    }

    private var content: some View {
        Group {
            if account.isLoggedIn { mailList } else { signedOut }
        }
        .modifier(MailMessageDestination(session: account.session, opened: $openMessage) { route in
            MailMessageView(
                route: route,
                session: viewModel.session,
                folderRoles: viewModel.folderRoles,
                otherFolders: viewModel.otherFolders,
                events: viewModel.events
            )
            // The browser opens as the link confirmation closes, from the view that showed it.
            .linkRouting()
        })
        .sheet(isPresented: $showLoginSheet) { MailLoginSheet(isPresented: $showLoginSheet) }
        .pageHeading(String(localized: "feature_school_mail"))
        .toolbar { MailToolbar(viewModel: viewModel, isLoggedIn: account.isLoggedIn, pull: pull) }
        .pageMenu(.mail)
        #if DEBUG
        .onChange(of: DevMailServerSettings.shared.revision) { _, _ in
            viewModel.resetForServerChange()
        }
        #endif
    }

    #if DEBUG
    private var isDeveloperServerOverridden: Bool { MailServerConfig.effective.isOverridden }
    #endif

    private var signedOut: some View {
        ScrollView {
            VStack(spacing: TigerDuckTheme.Spacing.lg) {
                #if DEBUG
                if isDeveloperServerOverridden { MailDeveloperServerBanner() }
                #endif
                MailLoginCard()
                    .padding(.top, TigerDuckTheme.Spacing.sm)
            }
            .padding(.bottom, TigerDuckTheme.Spacing.xl)
        }
        .background(Color.backgroundPrimary)
        .scrollDismissesKeyboard(.interactively)
        .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
    }

    private var mailList: some View {
        List {
            SearchField(
                text: $viewModel.searchText, prompt: String(localized: "action_search"),
                isFocused: $isSearchFocused
            ) { Task { await viewModel.submitSearch() } }
                .listRow(revealedBy: search)
            #if DEBUG
            if isDeveloperServerOverridden {
                MailDeveloperServerBanner()
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets())
            }
            #endif
            if account.showsAuthFailedBanner {
                NTUSTReauthErrorBanner(
                    message: String(localized: "school_mail_auth_failed_banner"),
                    onRetry: { showLoginSheet = true },
                    onDismiss: { account.authBannerDismissed = true }
                )
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            MailListNotices(viewModel: viewModel)
            MailFolderChipBar(
                roles: viewModel.folderRoles,
                others: viewModel.otherFolders,
                showsAllMail: viewModel.showsAllMailChip,
                selected: viewModel.selection,
                onSelect: { selection in Task { await viewModel.select(selection) } }
            )
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets())
            if viewModel.searchUsedLocalFallback {
                Label(String(localized: "school_mail_search_local_only"), systemImage: "info.circle")
                    .font(TigerDuckTheme.Typography.caption)
                    .foregroundStyle(Color.textSecondary)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            MailListRowsSection(viewModel: viewModel, actions: rowActions, accentColor: app.preferences.accentColor,
                                policy: app.preferences.visualStylePolicy, onOpen: open, onCompose: answer)
        }
        .modifier(MailRowActionsPresenter(list: viewModel, actions: rowActions, compose: $compose))
        .listStyle(.plain)
        .rowsSwipeRight()
        .scrollContentBackground(.hidden)
        .background(Color.backgroundPrimary)
        .loadingReveal()
        .revealsNewItems(viewModel.rows.map(\.id)) { $0.arrived(after: $1) }
        .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        .safeAreaInset(edge: .bottom, alignment: .trailing) {
            MailListBottomBar(hold: sendHold, showsCompose: !isSearchFocused) {
                compose = MailComposeContext(mode: .new)
            }
        }
        .pullToRevealSearch(search, isActive: isSearchFocused || !viewModel.searchText.isEmpty)
        .onChange(of: viewModel.searchText) { _, text in
            if text.isEmpty { viewModel.clearSearch() }
        }
        .pullToRefresh(pull) { await viewModel.refresh(forcingIndex: true) }
        .onAppear {
            isOnScreen = true
            drainDeepLink()
        }
        .onChange(of: app.router.pendingDeepLink) { _, _ in drainDeepLink() }
        .onChange(of: isCovered) { _, isCovered in
            if isCovered { rowActions.dropPendingReply() }
        }
        .sheet(item: $compose, onDismiss: { Task { await viewModel.refresh() } }) { context in
            MailComposeView(context: context, session: viewModel.session, folderRoles: viewModel.folderRoles,
                            events: viewModel.events)
        }
        .onChange(of: sendHold.deliveries) { Task { await viewModel.refresh() } }
        .task {
            await viewModel.refresh()
            viewModel.startPolling()
        }
        .onDisappear {
            isOnScreen = false
            viewModel.stopPolling()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { viewModel.stopPolling() }
            if phase == .active, isOnScreen { viewModel.startPolling(pollFirst: true) }
        }
    }

    private func open(_ row: MailListRow) {
        if row.folder == viewModel.folderRoles[.drafts] {
            compose = MailComposeContext(mode: .draft, folder: row.folder, uid: row.uid, uidValidity: row.uidValidity)
        } else {
            openMessage.set(MailMessageRoute(folder: row.folder, uid: row.uid, uidValidity: row.uidValidity), for: account.session.currentSignIn)
        }
    }

    private var isCovered: Bool {
        !isOnScreen || compose != nil || openMessage.value != nil
            || rowActions.sheet.value != nil || rowActions.moving != nil || rowActions.deletingForever != nil
    }

    private func answer(_ context: MailComposeContext) {
        guard !isCovered else { return }
        compose = context
    }

    private func drainDeepLink() {
        guard case .schoolMail(let folder, let uid, let uidValidity) = app.router.pendingDeepLink, account.isLoggedIn else { return }
        app.router.pendingDeepLink = nil
        let signIn = account.session.currentSignIn
        Task {
            await viewModel.select(.real(folder))
            if let uid { openMessage.set(MailMessageRoute(folder: folder, uid: uid, uidValidity: uidValidity), for: signIn) }
        }
    }

}
#endif
