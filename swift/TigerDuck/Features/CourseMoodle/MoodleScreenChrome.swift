import Defaults
import SwiftUI

struct MoodlePage: Hashable {
    let path: String

    static func forum(cmid: Int) -> MoodlePage { MoodlePage(path: "/mod/forum/view.php?id=\(cmid)") }
    static func discussion(_ id: Int) -> MoodlePage { MoodlePage(path: "/mod/forum/discuss.php?d=\(id)") }
    static func forums(courseId: Int) -> MoodlePage { MoodlePage(path: "/mod/forum/index.php?id=\(courseId)") }
    static func assignments(courseId: Int) -> MoodlePage { MoodlePage(path: "/mod/assign/index.php?id=\(courseId)") }
    static func course(_ id: Int) -> MoodlePage { MoodlePage(path: "/course/view.php?id=\(id)") }
    static func course(_ id: Int, anchor: String) -> MoodlePage { MoodlePage(path: "/course/view.php?id=\(id)#\(anchor)") }
    static func module(_ module: String, cmid: Int) -> MoodlePage { MoodlePage(path: "/mod/\(module)/view.php?id=\(cmid)") }

    var webURL: URL? { URL(string: path, relativeTo: AppConstants.moodleBaseURL)?.absoluteURL }

    var links: (open: URL?, fallback: URL?) {
        #if os(macOS)
        switch Defaults[.moodleOpenTarget] {
        case .app: (AppConstants.moodleDeepLink(redirectingTo: path), webURL)
        case .browser: (webURL, nil)
        }
        #else
        (AppConstants.moodleDeepLink(redirectingTo: path), webURL)
        #endif
    }
}

extension OpenURLAction {
    func callAsFunction(_ page: MoodlePage) async {
        let links = page.links
        guard let url = links.open ?? links.fallback else { return }
        await self(url, fallback: links.open == nil ? nil : links.fallback)
    }

    func callAsFunction(_ assignment: AssignmentStore.Assignment) async {
        guard let url = assignment.moodleOpenURL else { return }
        await self(url, fallback: assignment.moodleWebURL)
    }
}

struct MoodleLinkAction {
    fileprivate let open: (URL) -> Void

    func callAsFunction(_ url: URL) { open(url) }
}

extension EnvironmentValues {
    @Entry var openMoodleLink = MoodleLinkAction { _ in }
}

extension View {
    func moodleLinkOpening() -> some View {
        modifier(MoodleLinkOpening())
    }
}

private struct MoodleLinkOpening: ViewModifier {
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content.environment(\.openMoodleLink, MoodleLinkAction(open: open))
    }

    private func open(_ url: URL) {
        #if os(iOS)
        // `linkRouting()` opens a Moodle page in the TigerDuck browser, which signs it in.
        openURL(MoodlePage.browserURL(url))
        #else
        if SchoolWeb.isMoodlePage(url) {
            Task { await openURL(MoodlePage.browserURL(url), fallback: nil) }
            return
        }
        openURL(url)
        #endif
    }
}

extension View {
    func moodleListChrome<MenuItems: View>(
        title: String,
        page: MoodlePage?,
        showsSettings: Bool = true,
        showsGradeScale: Bool = false,
        willOpenPage: @escaping () -> Void = {},
        load: MoodleLoad = MoodleLoad(),
        refresh: (() async -> Void)? = nil,
        @ViewBuilder menuItems: () -> MenuItems = { EmptyView() }
    ) -> some View {
        modifier(MoodleListChrome(
            title: title, page: page, showsSettings: showsSettings, showsGradeScale: showsGradeScale,
            willOpenPage: willOpenPage, load: load, refresh: refresh, menuItems: menuItems()
        ))
        .loadingReveal()
    }

    func moodleArticleChrome(
        page: MoodlePage? = nil, load: MoodleLoad = MoodleLoad(), refresh: (() async -> Void)? = nil
    ) -> some View {
        modifier(MoodleArticleChrome(page: page, load: load, refresh: refresh)).loadingReveal()
    }

    #if os(macOS)
    fileprivate func moodleRefreshShortcut(_ pull: PullRefresh, refresh: (() async -> Void)?) -> some View {
        background {
            if let refresh {
                RefreshButton(pull: pull, action: refresh) { Text(verbatim: "") }
                    .keyboardShortcut("r", modifiers: .command)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
        }
    }
    #endif

    @ViewBuilder
    fileprivate func moodlePullToRefresh(_ pull: PullRefresh, refresh: (() async -> Void)?) -> some View {
        if let refresh { pullToRefresh(pull, action: refresh) } else { toastHost() }
    }
}

private struct MoodleListChrome<MenuItems: View>: ViewModifier {
    let title: String
    let page: MoodlePage?
    let showsSettings: Bool
    let showsGradeScale: Bool
    let willOpenPage: () -> Void
    let load: MoodleLoad
    let refresh: (() async -> Void)?
    let menuItems: MenuItems

    @State private var pull = PullRefresh()

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .moodlePullToRefresh(pull, refresh: refresh)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbar {
                if refresh != nil {
                    HeaderToolbarItem { SyncStatusDot(moodle: load, pull: pull) }
                }
                if showsGradeScale {
                    ToolbarItem(placement: .topBarTrailing) { GradeScaleButton(placement: .toolbar) }
                }
                if let page {
                    ToolbarItem(placement: .topBarTrailing) { MoodleOpenButton(page: page, willOpen: willOpenPage) }
                }
                if showsSettings {
                    ToolbarItem(placement: .topBarTrailing) {
                        PageMenuButton(page: .moodle, placement: .toolbar) {
                            menuItems
                            Section { PageSettingsButton() }
                        }
                    }
                }
            }
            .pageMenu(.moodle)
        #else
        content
            .moodlePullToRefresh(pull, refresh: refresh)
            .navigationBarBackButtonHidden(true)
            .safeAreaInset(edge: .top, spacing: 0) {
                MacMoodleTitleBar(title: title) {
                    if refresh != nil { SyncStatusDot(moodle: load, pull: pull) }
                    if let page { MoodleOpenButton(page: page, willOpen: willOpenPage) }
                }
            }
            .moodleRefreshShortcut(pull, refresh: refresh)
        #endif
    }
}

private struct MoodleArticleChrome: ViewModifier {
    let page: MoodlePage?
    let load: MoodleLoad
    let refresh: (() async -> Void)?

    @State private var pull = PullRefresh()

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .moodlePullToRefresh(pull, refresh: refresh)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                if refresh != nil {
                    HeaderToolbarItem { SyncStatusDot(moodle: load, pull: pull) }
                }
                if let page {
                    ToolbarItem(placement: .topBarTrailing) { MoodleOpenButton(page: page) }
                }
            }
        #else
        content
            .moodlePullToRefresh(pull, refresh: refresh)
            .navigationBarBackButtonHidden(true)
            .safeAreaInset(edge: .top, spacing: 0) {
                MacMoodleTitleBar(title: nil) {
                    if refresh != nil { SyncStatusDot(moodle: load, pull: pull) }
                    if let page { MoodleOpenButton(page: page) }
                }
            }
            .moodleRefreshShortcut(pull, refresh: refresh)
        #endif
    }
}

private struct MoodleOpenButton: View {
    let page: MoodlePage
    var willOpen: () -> Void = {}

    @Environment(\.openURL) private var openURL
    #if os(iOS)
    @Environment(\.openMoodleLinkIn) private var openIn
    @Default(.moodleOpenTarget) private var target
    #endif

    var body: some View {
        Group {
            #if os(iOS)
            if let openIn, LinkRouting.isMoodleAppInstalled, let link = page.links.open {
                Menu {
                    ForEach(Self.choices, id: \.target) { choice in
                        Toggle(isOn: Binding(get: { choice.target == target }, set: { _ in
                            willOpen()
                            openIn(link, in: choice.target)
                        })) {
                            Text(choice.title)
                        }
                    }
                } label: {
                    icon
                } primaryAction: {
                    open()
                }
                .accessibilityActions {
                    ForEach(Self.choices, id: \.target) { choice in
                        Button(String(localized: choice.title)) {
                            willOpen()
                            openIn(link, in: choice.target)
                        }
                    }
                }
            } else {
                Button(action: open) { icon }
            }
            #else
            Button(action: open) { icon }
            #endif
        }
        .accessibilityLabel(String(localized: "action_open_in_moodle"))
    }

    private static let choices: [(target: MoodleOpenTarget, title: LocalizedStringResource)] = [
        (.app, "action_open_in_moodle_app"), (.browser, "action_open_in_app_browser"),
    ]

    private var icon: some View { Image(systemName: "arrow.up.right.square") }

    private func open() {
        willOpen()
        Task { await openURL(page) }
    }
}

#if os(macOS)
private struct MacMoodleTitleBar<Trailing: View>: View {
    let title: String?
    @ViewBuilder let trailing: Trailing

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack(spacing: TigerDuckTheme.Spacing.sm) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.headline)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "action_back"))
            if let title {
                Text(title)
                    .font(TigerDuckTheme.Typography.headline)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            trailing
        }
        .padding(.horizontal, TigerDuckTheme.Spacing.md)
        .padding(.vertical, TigerDuckTheme.Spacing.sm)
        .background(.bar)
    }
}
#endif
