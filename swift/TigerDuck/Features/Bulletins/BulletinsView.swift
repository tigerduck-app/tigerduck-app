import Defaults
import SwiftUI

struct BulletinsView: View {
    var embedded: Bool = false

    @Environment(AppEnvironment.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel = BulletinsViewModel()
    @AccountDefault(.bulletinsSyncedAt) private var bulletinsSyncedAt
    private let taxonomy = BulletinTaxonomyStore.shared
    @State private var readState = BulletinReadStateStore()
    @State private var detailingBulletin: BulletinAPI.BulletinSummary?
    @State private var inflightDeepLinkIds: Set<Int> = []
    @State private var unreadOnly: Bool = false
    @State private var isSearchRevealed = false
    @State private var pull = PullRefresh()
    @FocusState private var isSearchFocused: Bool
    @State private var lastBackgroundedAt: Date?

    var body: some View {
        Group {
            if embedded {
                content
            } else {
                NavigationStack { content }
            }
        }
        .task(id: app.authService.hasStoredCredentials) {
            guard app.authService.hasStoredCredentials else { return }
            async let bulletins: Void = viewModel.loadIfNeeded()
            await taxonomy.loadIfNeeded(for: await app.authService.session.startingSignIn)
            await bulletins
        }
        .onDisappear { viewModel.pausePrefetch() }
        .onChange(of: scenePhase) { oldPhase, newPhase in
            if oldPhase == .background, newPhase == .active,
               let last = lastBackgroundedAt,
               Date().timeIntervalSince(last) > 300 {
                isSearchFocused = false
                viewModel.searchText = ""
            }
            if newPhase == .background {
                lastBackgroundedAt = Date()
            }
            #if os(iOS)
            if newPhase == .active {
                drainPendingBulletinDeepLink()
            }
            #endif
        }
        #if os(iOS)
        .onAppear { drainPendingBulletinDeepLink() }
        .onChange(of: app.router.pendingDeepLink) { _, _ in
            drainPendingBulletinDeepLink()
        }
        .onChange(of: viewModel.loadState) { _, newState in
            if case .loaded = newState {
                drainPendingBulletinDeepLink()
            }
        }
        #endif
    }

    #if os(iOS)
    private func drainPendingBulletinDeepLink() {
        guard let id = app.router.pendingBulletin(signedIn: app.authService.hasStoredCredentials) else { return }
        guard !inflightDeepLinkIds.contains(id) else { return }
        inflightDeepLinkIds.insert(id)
        Task {
            defer { inflightDeepLinkIds.remove(id) }
            let summary: BulletinAPI.BulletinSummary?
            do {
                summary = try await viewModel.summary(forId: id)
            } catch {
                return
            }
            if case .bulletin(let pendingId) = app.router.pendingDeepLink,
               pendingId == id {
                app.router.pendingDeepLink = nil
            }
            if let summary {
                detailingBulletin = summary
            }
        }
    }
    #endif

    private var unreadShown: [Int] {
        viewModel.unreadShown(isRead: readState.isRead)
    }

    private var content: some View {
        List {
            if isSearchRevealed || !viewModel.searchText.isEmpty {
                SearchField(
                    text: $viewModel.searchText, prompt: String(localized: "bulletin_search_prompt"),
                    isFocused: $isSearchFocused
                )
                .listRow()
            }
            if !filtersAvailable.isEmpty {
                Section {
                    filtersBlock
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(
                    top: TigerDuckTheme.Spacing.sm,
                    leading: 0,
                    bottom: TigerDuckTheme.Spacing.sm,
                    trailing: 0
                ))
            }

            // Without a section of their own, the rows' section moves when the search row above comes and
            // goes, and the List fades them out and in.
            Section { bodySection }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.backgroundPrimary)
        .loadingReveal()
        .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        .pageHeading(String(localized: "feature_announcements"))
        .toolbar {
            BulletinsToolbar(
                unreadOnly: $unreadOnly,
                unreadShown: unreadShown,
                readState: readState,
                bulletinsSyncedAt: bulletinsSyncedAt,
                pull: pull
            )
        }
        .pullToRevealSearch(isRevealed: $isSearchRevealed, isActive: isSearchFocused || !viewModel.searchText.isEmpty)
        .pullToRefresh(pull) { await viewModel.refresh() }
        .navigationDestination(item: $detailingBulletin) { row in
            BulletinDetailView(
                bulletin: row,
                taxonomy: taxonomy,
                readState: readState
            )
        }
    }

    private var filtersAvailable: [BulletinAPI.OrgLabel] {
        app.authService.hasStoredCredentials ? taxonomy.state.taxonomy?.orgs ?? [] : []
    }

    @ViewBuilder
    private var filtersBlock: some View {
        if let tax = taxonomy.state.taxonomy {
            VStack(spacing: TigerDuckTheme.Spacing.sm) {
                FilterChipBar(
                    title: String(localized: "bulletin_filter_dept"),
                    options: tax.orgs.map { (id: $0.rawId, label: $0.label) },
                    selected: viewModel.selectedOrgs,
                    policy: app.preferences.visualStylePolicy,
                    onToggle: { viewModel.toggleOrg($0) }
                )
                FilterChipBar(
                    title: String(localized: "bulletin_filter_tag"),
                    options: tax.tags.map { (id: $0.rawId, label: $0.label) },
                    selected: viewModel.selectedTags,
                    policy: app.preferences.visualStylePolicy,
                    onToggle: { viewModel.toggleTag($0) }
                )
            }
        }
    }

    private var bodySection: some View {
        BulletinRows(
            viewModel: viewModel,
            taxonomy: taxonomy,
            readState: readState,
            unreadOnly: unreadOnly,
            detailingBulletin: $detailingBulletin
        )
    }
}
