import SwiftUI

/// A page's pull to refresh, drawn by its `SyncStatusDot` rather than a spinner above the list: a
/// ring that fills as the list is pulled past its top, and a refresh that starts when it is let go
/// full.
@MainActor
@Observable
final class PullRefresh {
    static let distance: CGFloat = 110
    static let steps = 10

    fileprivate(set) var progress: CGFloat = 0
    /// The furthest step of `distance` this pull has reached; a light tap marks each new one.
    fileprivate(set) var step = 0
    fileprivate(set) var isRefreshing = false
    fileprivate(set) var isPulledWhileRefreshing = false
    @ObservationIgnored fileprivate var releases: [CheckedContinuation<Void, Never>] = []

    fileprivate func refresh(_ action: () async -> Void) async {
        isRefreshing = true
        await action()
        isRefreshing = false
    }

    static func step(after previous: Int, at progress: CGFloat) -> Int {
        progress == 0 ? 0 : max(previous, Int(progress * CGFloat(steps)))
    }
}

extension View {
    func pullToRefresh(_ pull: PullRefresh, action: @escaping () async -> Void) -> some View {
        modifier(PullToRefresh(pull: pull, action: action))
    }
}

#if os(iOS)
private struct PullToRefresh: ViewModifier {
    let pull: PullRefresh
    let action: () async -> Void

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControlEnabled
    @State private var offset: CGFloat = 0
    @State private var restingTop: CGFloat = 0
    @State private var phase = ScrollPhase.idle
    @State private var isHeldBySystem = false

    /// `refreshable`'s spinner gives way to the dot's ring.
    private static let hidesSystemSpinner: Void = { UIRefreshControl.appearance().tintColor = .clear }()

    func body(content: Content) -> some View {
        _ = Self.hidesSystemSpinner
        // `refreshable` stays for its system control: a sheet then leaves a pull at the top to the
        // list instead of dismissing, and VoiceOver's and Switch Control's scrolls refresh through it.
        return content
            .refreshable { await systemRefresh() }
            .onScrollGeometryChange(for: Geometry.self) { geometry in
                Geometry(offset: geometry.contentOffset.y, top: geometry.contentInsets.top)
            } action: { _, geometry in
                offset = geometry.offset
                // The system control insets the list while it runs; a pull counts from the list at rest.
                if phase == .idle, !isHeldBySystem { restingTop = geometry.top }
                update()
            }
            .onScrollPhaseChange { oldPhase, newPhase in
                phase = newPhase
                if oldPhase == .interacting, newPhase != .interacting {
                    if pulled >= PullRefresh.distance, !pull.isRefreshing {
                        pull.isRefreshing = true
                        Task { await refresh() }
                    }
                    releaseSystemControl()
                }
                update()
            }
            .onDisappear(perform: releaseSystemControl)
            .sensoryFeedback(.impact(weight: .light), trigger: pull.step) { old, new in
                new > old && new < PullRefresh.steps
            }
            .sensoryFeedback(.impact(weight: .heavy), trigger: pull.progress >= 1) { _, isFull in isFull }
            .overlay(alignment: .top) {
                if pull.isPulledWhileRefreshing {
                    Text(String(localized: "refreshing_message"))
                        .font(TigerDuckTheme.Typography.caption)
                        .foregroundStyle(Color.textSecondary)
                        .padding(.top, TigerDuckTheme.Spacing.md)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: pull.isPulledWhileRefreshing)
    }

    private struct Geometry: Equatable {
        let offset: CGFloat
        let top: CGFloat
    }

    private var pulled: CGFloat { max(0, -(offset + restingTop)) }

    private func update() {
        let isPulling = phase == .interacting && pulled > 0
        pull.progress = isPulling && !pull.isRefreshing ? min(1, pulled / PullRefresh.distance) : 0
        pull.step = PullRefresh.step(after: pull.step, at: pull.progress)
        pull.isPulledWhileRefreshing = isPulling && pull.isRefreshing
    }

    /// The system control starts partway through a touch pull and holds the list down until this
    /// returns, so it waits for the release, which decides on its own whether to refresh.
    private func systemRefresh() async {
        guard !voiceOverEnabled, !switchControlEnabled else { return await refresh() }
        guard phase == .interacting else { return }
        isHeldBySystem = true
        await withCheckedContinuation { pull.releases.append($0) }
        isHeldBySystem = false
    }

    private func releaseSystemControl() {
        let waiting = pull.releases
        pull.releases = []
        waiting.forEach { $0.resume() }
    }

    private func refresh() async {
        await pull.refresh(action)
        update()
    }
}
#else
private struct PullToRefresh: ViewModifier {
    let pull: PullRefresh
    let action: () async -> Void

    func body(content: Content) -> some View {
        content.refreshable { await pull.refresh(action) }
    }
}
#endif
