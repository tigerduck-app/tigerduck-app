import Defaults
import SwiftUI
import UserNotifications

struct SettingsView: View {
    @State private var sheets = SettingsSheetState()

    var body: some View {
        SettingsList(sheets: sheets)
            .settingsEnvironment()
    }
}

struct SettingsList: View {
    let sheets: SettingsSheetState

    @Environment(\.settingsState) private var state
    @Environment(\.scenePhase) private var scenePhase
    @State private var query: String
    @State private var search = SearchReveal()
    @FocusState private var isSearchFocused: Bool
    @State private var revealed: SettingsMark?
    @State private var next: SettingsDestination?
    @State private var jump: SettingsJump
    @State private var notificationsAuthorized = true
    @State private var storageBytes: Int?
    @Default(.appIcon) private var appIcon

    init(sheets: SettingsSheetState, query: String = "", jump: SettingsJump? = nil) {
        self.sheets = sheets
        _query = State(initialValue: query)
        _jump = State(initialValue: jump ?? SettingsJump())
    }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                let showsSections = query.allSatisfy(\.isWhitespace)
                SearchField(text: $query, prompt: String(localized: "action_search"), isFocused: $isSearchFocused)
                    .groupedListRow(revealedBy: search, isAboveHeader: showsSections)
                if showsSections {
                    Group { sections }
                        .onAppear {
                            guard let mark = revealed else { return }
                            revealed = nil
                            jump.flash(mark, scrolling: proxy)
                        }
                } else {
                    Section { SettingsSearchResults(query: query, state: state, open: open) }
                }
            }
            // SwiftUI reports no scroll phases for a list of the automatic style.
            .listStyle(.insetGrouped)
            .contentMargins(.top, 0, for: .scrollContent)
            .pullToRevealSearch(search, isActive: isSearchFocused || !query.isEmpty)
            .onAppear(perform: endJumpCutShort)
            .onDisappear { jump.left(nil) }
        }
        .navigationDestination(item: $next) { $0.view.environment(jump) }
        .navigationTitle(String(localized: "feature_settings"))
        .inlineNavigationTitle()
        .toastHost()
        .syncOnQuestion()
        .task { await refreshNotificationsAuthorization() }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                Task { await refreshNotificationsAuthorization() }
            }
        }
        .modifier(SettingsSheets(state: sheets, jump: jump))
        .environment(jump)
    }

    @ViewBuilder
    private var sections: some View {
        SettingsAccountSection(sheets: sheets)
        SettingsAppearanceSection(sheets: sheets)
        SettingsNotificationsSection(isAuthorized: notificationsAuthorized) { next = $0 }
        Section(String(localized: "settings_section_pages")) {
            pageLinks([.home, .classTable, .mail, .library])
        }
        Section(String(localized: "cloud_sync_title")) {
            NavigationLink {
                SettingsDestination.tigerSync.view
            } label: {
                LabeledContent(SettingsRow.tigerSync.label, value: String(localized: state.isCloudSyncOn
                    ? "settings_sync_status_on" : "settings_sync_status_off"))
            }
            .settingsRow(.tigerSync)
        }
        // No in-app picker: the user picks the app language in the per-app
        // picker in iOS Settings, and iOS restarts the process on selection.
        Section(String(localized: "feature_category_language")) {
            Button(action: Self.openSystemSettings) {
                HStack {
                    Text(SettingsRow.language.label)
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "arrow.up.right.square")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .settingsRow(.language)
        }
        otherSection
        SettingsAboutSection(sheets: sheets)
        #if DEBUG
        SettingsDeveloperSection()
        #endif
    }

    private var otherSection: some View {
        Section(String(localized: "settings_section_other_settings")) {
            NavigationLink {
                SettingsDestination.appIcon.view
            } label: {
                LabeledContent(SettingsRow.appIcon.label, value: String(localized: AppIcon.titleKey(of: appIcon)))
            }
            .settingsRow(.appIcon)
            NavigationLink(SettingsRow.apiEndpoint.label) {
                SettingsDestination.apiEndpoint.view
            }
            .settingsRow(.apiEndpoint)
            NavigationLink {
                SettingsDestination.storage.view
            } label: {
                LabeledContent(SettingsRow.storage.label) {
                    Text(storageBytes.map { StorageSizes.text($0) } ?? "…")
                        .monospacedDigit()
                }
            }
            .task { storageBytes = await StorageCleaner.live.measure().total }
            .settingsRow(.storage)
            pageLinks([.browser, .moodle])
        }
    }

    private func pageLinks(_ pages: [PageSettings]) -> some View {
        ForEach(pages.filter { $0.isShown(in: state) }) { page in
            NavigationLink(String(localized: page.titleKey)) { page.view }
        }
    }

    private func open(_ result: SettingsSearchResult) {
        jump.target = result.route.isEmpty ? nil : result
        guard let first = result.route.first else {
            (query, isSearchFocused) = ("", false)
            revealed = result.mark
            return
        }
        if first == .tabEditor { sheets.showingTabEditor = true } else { next = first }
    }

    private func endJumpCutShort() {
        if next == nil { jump.target = nil }
    }

    static func openSystemSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    private func refreshNotificationsAuthorization() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        let status = settings.authorizationStatus
        notificationsAuthorized = status == .authorized || status == .provisional || status == .ephemeral
    }
}

private struct SettingsSearchResults: View {
    let query: String
    let state: SettingsState
    let open: (SettingsSearchResult) -> Void

    var body: some View {
        let results = SettingsSearch.results(for: query, in: state)
        if results.isEmpty {
            ContentUnavailableView.search(text: query)
                .listRowBackground(Color.clear)
        }
        ForEach(results) { result in
            Button { open(result) } label: {
                HStack {
                    Text(result.text).foregroundStyle(Color.primary)
                    if let first = result.route.first, first != .tabEditor {
                        Spacer()
                        ButtonDisclosureIndicator()
                    }
                }
            }
        }
    }
}
