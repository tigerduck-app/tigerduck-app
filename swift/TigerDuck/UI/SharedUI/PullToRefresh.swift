import SwiftUI

/// A page's pull to refresh, drawn by its `SyncStatusDot` rather than a spinner above the list: a
/// ring that fills as the list is pulled past its top, and a refresh that starts when it is let go
/// full.
@MainActor
@Observable
final class PullRefresh {
    static let distance: CGFloat = 110
    static let steps = 100

    fileprivate(set) var progress: CGFloat = 0
    fileprivate(set) var step = 0
    fileprivate(set) var isRefreshing = false
    fileprivate(set) var isPulledWhileRefreshing = false
    private(set) var heldBackUntil: ContinuousClock.Instant?
    @ObservationIgnored fileprivate var releases: [CheckedContinuation<Void, Never>] = []
    private let limit: PullLimit

    init(limit: PullLimit = .shared) { self.limit = limit }

    enum Start { case started, alreadyRefreshing, heldBack }

    func start(at now: ContinuousClock.Instant = .now) -> Start {
        guard !isRefreshing else { return .alreadyRefreshing }
        guard !isHeldBack(at: now) else { return .heldBack }
        limit.noteStart(at: now)
        isRefreshing = true
        return .started
    }

    func isHeldBack(at now: ContinuousClock.Instant = .now) -> Bool {
        heldBackUntil = limit.wait(at: now).map { now + $0 }
        return heldBackUntil != nil
    }

    func loadUncounted(_ load: () async -> Void) async {
        isRefreshing = true
        await finish(load)
    }

    func finish(_ action: () async -> Void) async {
        await action()
        isRefreshing = false
    }

    func holdBackEnded() { heldBackUntil = nil }

    static func step(after previous: Int, at progress: CGFloat) -> Int {
        let exact = progress * CGFloat(steps), halfAStepLower = Int(exact + 0.5)
        return max(Int(exact), min(previous, halfAStepLower))
    }
}

extension View {
    /// `hostsToast` is false on a page that has a `toastHost()` of its own, so that one toast shows at a time.
    @ViewBuilder
    func pullToRefresh(_ pull: PullRefresh, hostsToast: Bool = true, action: @escaping () async -> Void) -> some View {
        let page = modifier(PullToRefresh(pull: pull, action: action))
        if hostsToast { page.toastHost() } else { page }
    }
}

#if os(iOS)
private struct PullToRefresh: ViewModifier {
    let pull: PullRefresh
    let action: () async -> Void

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControlEnabled
    @Environment(\.showToast) private var showToast
    @State private var offset: CGFloat = 0
    @State private var restingTop: CGFloat = 0
    @State private var phase = ScrollPhase.idle
    @State private var isRefused = false

    /// `refreshable`'s spinner gives way to the dot's ring.
    private static let hidesSystemSpinner: Void = { UIRefreshControl.appearance().tintColor = .clear }()

    func body(content: Content) -> some View {
        _ = Self.hidesSystemSpinner
        // `refreshable` stays for its system control: a sheet then leaves a pull at the top to the
        // list instead of dismissing, and VoiceOver's and Switch Control's scrolls refresh through it.
        return content
            .refreshable { await systemRefresh() }
            // The system control insets the list while it runs, and a folded search field shortens the
            // list's inset, so a pull counts from the page's own safe area.
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { restingTop = $0 }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, newOffset in
                offset = newOffset
                update()
            }
            .onScrollPhaseChange { oldPhase, newPhase in
                phase = newPhase
                if oldPhase == .interacting, newPhase != .interacting {
                    if pulled >= PullRefresh.distance, !isRefused, pull.begin(showToast) { Task { await finish() } }
                    releaseSystemControl()
                }
                update()
            }
            .onDisappear(perform: releaseSystemControl)
            .sensoryFeedback(trigger: pull.step) { old, new in
                guard new > old else { return nil }
                guard new == PullRefresh.steps else { return .impact(weight: .light) }
                return pull.heldBackUntil == nil ? .impact(weight: .heavy) : nil
            }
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

    private var pulled: CGFloat { max(0, -(offset + restingTop)) }

    private func update() {
        let isPulling = phase == .interacting && pulled > 0
        let wasFull = pull.progress >= 1
        pull.progress = isPulling && !pull.isRefreshing ? min(1, pulled / PullRefresh.distance) : 0
        pull.step = PullRefresh.step(after: pull.step, at: pull.progress)
        pull.isPulledWhileRefreshing = isPulling && pull.isRefreshing
        if !isPulling { isRefused = false }
        if pull.progress >= 1, !wasFull, !isRefused, pull.isHeldBack() {
            isRefused = true
            PullLimit.refuse(showToast)
        }
    }

    /// The system control starts partway through a touch pull and holds the list down until this
    /// returns, so it waits for the release, which decides on its own whether to refresh.
    private func systemRefresh() async {
        guard !voiceOverEnabled, !switchControlEnabled else {
            if !isRefused, pull.begin(showToast) { await finish() }
            return
        }
        guard phase == .interacting else { return }
        await withCheckedContinuation { pull.releases.append($0) }
    }

    private func releaseSystemControl() {
        let waiting = pull.releases
        pull.releases = []
        waiting.forEach { $0.resume() }
    }

    private func finish() async {
        await pull.finish(action)
        update()
    }
}
#else
private struct PullToRefresh: ViewModifier {
    let pull: PullRefresh
    let action: () async -> Void

    @Environment(\.showToast) private var showToast

    func body(content: Content) -> some View {
        content.refreshable { if pull.begin(showToast) { await pull.finish(action) } }
    }
}
#endif

private extension PullRefresh {
    func begin(_ showToast: ShowToastAction) -> Bool {
        if isRefreshing { TransientRetry.hurry() }
        let start = start()
        if start == .heldBack { PullLimit.refuse(showToast) }
        return start == .started
    }
}

private extension PullLimit {
    static func refuse(_ showToast: ShowToastAction) {
        showToast(PullLimit.reachedMessage, at: .top)
        #if os(iOS)
        Task {
            let haptic = UIImpactFeedbackGenerator(style: .rigid)
            for _ in 0..<3 {
                haptic.impactOccurred()
                try? await AppClock.sleep(until: .now + .milliseconds(90))
            }
        }
        #endif
    }
}

struct RetryButton: View {
    var limit = PullLimit.shared
    let action: () -> Void

    @Environment(\.showToast) private var showToast

    var body: some View {
        Button(String(localized: "action_retry")) {
            guard limit.wait(at: .now) == nil else { return PullLimit.refuse(showToast) }
            limit.noteStart(at: .now)
            action()
        }
    }
}

#if os(macOS)
struct RefreshButton<Label: View>: View {
    let pull: PullRefresh
    let action: () async -> Void
    @ViewBuilder let label: Label

    @Environment(\.showToast) private var showToast

    var body: some View {
        Button {
            if pull.begin(showToast) { Task { await pull.finish(action) } }
        } label: { label }
    }
}
#endif
