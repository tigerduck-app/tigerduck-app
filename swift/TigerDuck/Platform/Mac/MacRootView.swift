#if os(macOS)
import SwiftUI

struct MacRootView: View {
    @Environment(AppEnvironment.self) private var app

    var body: some View {
        Group {
            if app.authService.hasStoredCredentials || app.didSkipMacLogin {
                MacContentView()
            } else {
                MacLoginView()
            }
        }
        .tlsPinPrompt()
        .tint(app.preferences.accentTint)
    }
}

enum MacSidebarItem: Hashable {
    case feature(AppFeature)
    case more
}

struct MacContentView: View {
    @Environment(AppEnvironment.self) private var app
    @State private var selection: MacSidebarItem = .more

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationTitle(String(localized: "app_name"))
                .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 280)
        } detail: {
            detail
                .frame(minWidth: 640, minHeight: 480)
        }
        .onAppear {
            seedSelectionIfNeeded()
            drainPendingWidgetDestination()
        }
        .onChange(of: pinnedFeatures) { _, _ in
            seedSelectionIfNeeded()
        }
        .onChange(of: app.router.pendingWidgetDestination) { _, _ in
            drainPendingWidgetDestination()
        }
        .onChange(of: app.router.pendingTab) { _, feature in
            guard let feature else { return }
            app.router.pendingTab = nil
            if pinnedFeatures.contains(feature) {
                selection = .feature(feature)
            } else {
                app.router.pendingMoreDeepLink = feature
            }
        }
    }

    private func drainPendingWidgetDestination() {
        guard let destination = app.router.pendingWidgetDestination else { return }
        switch destination {
        case .classTable:
            ImportedClassTableStore.shared.show(nil)
            let route = AppFeature.tabRoute(to: .classTable, visibleTabs: pinnedFeatures)
            selection = route.moreDeepLink == nil ? .feature(.classTable) : .more
            app.router.pendingMoreDeepLink = route.moreDeepLink
        case .library:
            selection = .more
        }
        app.router.clearPendingWidgetDestination()
    }

    private var isUsingMacFallbackTabs: Bool {
        app.preferences.macConfiguredTabs == AppFeature.macDefaultTabs
    }

    private var sourceConfiguredTabs: [AppFeature] {
        app.preferences.macConfiguredTabs
    }

    @ViewBuilder
    private var sidebar: some View {
        VStack(spacing: 0) {
            List(selection: $selection) {
                Section {
                    ForEach(pinnedFeatures) { feature in
                        NavigationLink(value: MacSidebarItem.feature(feature)) {
                            Label(feature.displayName, systemImage: feature.iconName)
                        }
                    }
                }

                Section {
                    NavigationLink(value: MacSidebarItem.more) {
                        Label(String(localized: "feature_more"), systemImage: AppFeature.more.iconName)
                    }
                }
            }
            .listStyle(.sidebar)

            Divider()
            SettingsLink {
                Label(String(localized: "feature_settings"), systemImage: "gearshape")
                    .foregroundStyle(.primary)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(",", modifiers: .command)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background)
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch selection {
        case .feature(let feature):
            MacFeatureDetail(feature: feature)
                .navigationTitle(feature.displayName)
        case .more:
            MacMoreView()
                .navigationTitle(String(localized: "feature_more"))
        }
    }

    private var pinnedFeatures: [AppFeature] {
        sourceConfiguredTabs.filter { $0.isAvailableOnMac }
    }

    private func seedSelectionIfNeeded() {
        if case .feature(let current) = selection, !pinnedFeatures.contains(current) {
            selection = pinnedFeatures.first.map(MacSidebarItem.feature) ?? .more
        }
        if case .more = selection, !pinnedFeatures.isEmpty, isUsingMacFallbackTabs {
            selection = pinnedFeatures.first.map(MacSidebarItem.feature) ?? .more
        }
    }
}

/// On the outer `NavigationSplitView` detail the refresh button would vanish on a push: on macOS More's
/// inner `NavigationStack` owns the pushed view's toolbar.
struct MacFeatureDetail: View {
    let feature: AppFeature

    @State private var refreshShortcutClaimed = false
    @State private var pull = PullRefresh()

    var body: some View {
        content
            .onPreferenceChange(MacRefreshShortcutClaimKey.self) { refreshShortcutClaimed = $0 }
            .toolbar {
                if ![.gpa, .announcements, .informationSystem].contains(feature) {
                    ToolbarItem(placement: .primaryAction) {
                        HStack(spacing: 8) {
                            SyncStatusDot(servers: serversForFeature, lastSynced: .schoolData, pull: pull)
                            MacGlobalRefreshButton(pull: pull, takesShortcut: !refreshShortcutClaimed)
                        }
                    }
                }
            }
            .toastHost()
    }

    private var serversForFeature: [ServerKind] {
        switch feature {
        case .home: [.moodle, .backend]
        case .classTable: ServerKind.classTableSources
        case .calendar: [.moodle, .courseSelection, .backend]
        default: ServerKind.allCases
        }
    }

    @ViewBuilder
    private var content: some View {
        switch feature {
        case .home:
            MacHomeView()
        case .classTable:
            MacClassTableView()
        case .calendar:
            MacCalendarView()
        case .announcements:
            MacBulletinsView()
        case .gpa:
            MacScoreView()
        case .informationSystem:
            InformationSystemView(embedded: true)
        default:
            MacFeaturePlaceholder(
                feature: feature,
                summary: "This feature isn't ported to macOS yet."
            )
        }
    }
}

struct MacRefreshShortcutClaimKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

struct MacGlobalRefreshButton: View {
    let pull: PullRefresh
    var takesShortcut = true

    @Environment(AppEnvironment.self) private var app

    var body: some View {
        ZStack {
            RefreshButton(pull: pull) {
                app.activation.refresh(recheckSubmissions: true)
                await app.activation.refreshTask?.value
            } label: {
                Label(String(localized: "desktop_action_refresh"), systemImage: "arrow.clockwise")
            }
            .keyboardShortcut(takesShortcut ? KeyboardShortcut("r", modifiers: .command) : nil)
            .help(String(localized: "desktop_action_refresh_help"))
            .opacity(isSyncing ? 0 : 1)
            .disabled(isSyncing)

            if isSyncing {
                ProgressView()
                    .controlSize(.small)
                    .help(String(localized: "desktop_action_refreshing"))
            }
        }
    }

    private var isSyncing: Bool {
        NTUSTSessionManager.shared.loadingState == .loading
    }
}

struct MacFeaturePlaceholder: View {
    let feature: AppFeature
    let summary: String

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: feature.iconName)
                .font(.system(size: 56))
                .foregroundStyle(.tint)
            Text(feature.displayName)
                .font(.largeTitle.bold())
            Text(summary)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
#endif
