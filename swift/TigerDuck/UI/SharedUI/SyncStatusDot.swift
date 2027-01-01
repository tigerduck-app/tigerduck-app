import Defaults
import SwiftUI

struct SyncStatusDot: View {
    struct Source: Identifiable {
        let id: String
        let icon: String
        let name: String
        let status: ServerStatus
        let text: String
    }

    enum LastSynced: Equatable {
        case schoolData
        case at(Date?)
        case hidden
    }

    private enum Mode {
        case servers([ServerKind])
        case single(Source, isLoading: Bool)
    }

    private let mode: Mode
    private let lastSynced: LastSynced
    private let pull: PullRefresh?

    init(servers: [ServerKind], lastSynced: LastSynced, pull: PullRefresh? = nil) {
        mode = .servers(servers)
        self.lastSynced = lastSynced
        self.pull = pull
    }

    init(
        status: ServerStatus, label: String, icon: String, text: String, isLoading: Bool = false,
        lastSynced: LastSynced, pull: PullRefresh? = nil
    ) {
        mode = .single(
            Source(id: label, icon: icon, name: label, status: status, text: text),
            isLoading: isLoading
        )
        self.lastSynced = lastSynced
        self.pull = pull
    }

    /// A Moodle page's dot, which tells of that page's own feed rather than of Moodle overall.
    init(moodle load: MoodleLoad, pull: PullRefresh?) {
        self.init(
            status: load.status, label: SyncStatusText.serverName(.moodle), icon: ServerKind.moodle.icon,
            text: Self.statusText(load.status), isLoading: load.isRefreshing, lastSynced: .hidden, pull: pull
        )
    }

    @Environment(AppEnvironment.self) private var app: AppEnvironment?
    /// Observed rather than read through `Defaults[...]`. `isMinimal` feeds
    /// `sources`, which the body reads, and a bare subscript is a read
    /// SwiftUI never subscribes to -- so switching sync off left the row on
    /// whatever word it already had until something unrelated forced a
    /// redraw, which is the opposite of what `isMinimal` is for.
    @AccountDefault(.cloudSyncEnabled) private var cloudSyncEnabled
    @AccountDefault(.schoolDataSyncedAt) private var schoolDataSyncedAt
    @State private var showDetails = false

    private let tracker = ServerStatusTracker.shared
    private let session = NTUSTSessionManager.shared

    static func summary(loadingState: LoadingState, statuses: [ServerStatus]) -> ServerStatus {
        SyncStatusText.summary(loadingState: loadingState, statuses: statuses)
    }

    private var isLoading: Bool {
        if pull?.isRefreshing == true { return true }
        if isSignedOutOfServers { return false }
        switch mode {
        case .servers(let servers): return session.loadingState == .loading || servers.contains(where: tracker.isRetrying)
        case .single(_, let isLoading): return isLoading
        }
    }

    private var pullProgress: CGFloat { pull?.progress ?? 0 }
    private var heldBackUntil: ContinuousClock.Instant? { pull?.heldBackUntil }

    static func isShown(
        summary: ServerStatus, isLoading: Bool, showsDetails: Bool, isPulled: Bool = false, isHeldBack: Bool = false
    ) -> Bool {
        isLoading || summary == .failed || showsDetails || isPulled || isHeldBack
    }

    private var isSignedIn: Bool { app?.authService.hasStoredCredentials ?? false }

    /// Without an account the servers answer nothing, so the dot tells only of a pull.
    private var isSignedOutOfServers: Bool {
        if case .servers = mode { !isSignedIn } else { false }
    }

    private func isMinimal(_ server: ServerKind) -> Bool {
        server == .backend && !cloudSyncEnabled
    }

    private var sources: [Source] {
        switch mode {
        case .servers(let servers):
            servers.map { server in
                let status = tracker.status(for: server)
                return Source(
                    id: server.id, icon: server.icon, name: SyncStatusText.serverName(server),
                    status: status,
                    text: isMinimal(server) && status == .ok
                        ? String(localized: "sync_status_minimal")
                        : Self.statusText(status)
                )
            }
        case .single(let source, _):
            [source]
        }
    }

    private var summary: ServerStatus {
        if isSignedOutOfServers { return .unknown }
        switch mode {
        case .servers:
            return Self.summary(loadingState: session.loadingState, statuses: sources.map(\.status))
        case .single(let source, _):
            return source.status
        }
    }

    private var accessibilityStatusText: String {
        if heldBackUntil != nil, !isLoading { return String(localized: PullLimit.reachedMessage) }
        let syncing = String(localized: "sync_status_syncing")
        if case .single(let source, _) = mode { return isLoading ? "\(syncing), \(source.text)" : source.text }
        if isLoading { return syncing }
        if case .servers(let servers) = mode,
           servers.allSatisfy(isMinimal), summary == .ok {
            return String(localized: "sync_status_minimal")
        }
        return Self.statusText(summary)
    }

    private var errorMessage: String? {
        guard case .servers(let servers) = mode else { return nil }
        if case .error(let message) = session.loadingState { return message }
        return servers.lazy.compactMap { tracker.note(for: $0) }.first
    }

    var body: some View {
        FadingStatusDot(
            isShown: Self.isShown(
                summary: summary, isLoading: isLoading, showsDetails: showDetails, isPulled: pullProgress > 0,
                isHeldBack: heldBackUntil != nil
            ),
            isLoading: isLoading, hasFailed: summary == .failed, isInUse: showDetails || pullProgress > 0 || heldBackUntil != nil
        ) { dot }
            .task(id: heldBackUntil) {
                guard let heldBackUntil else { return }
                do { try await AppClock.sleep(until: heldBackUntil) } catch { return }
                pull?.holdBackEnded()
            }
    }

    private var dot: some View {
        Button {
            if summary == .failed { withTransaction(\.disablesAnimations, true) { showDetails = true } }
        } label: {
            SyncStatusMark(status: summary, isLoading: isLoading, pullProgress: pullProgress, heldBackUntil: heldBackUntil)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(summary == .failed)
        .accessibilityRemoveTraits(summary == .failed ? [] : .isButton)
        .accessibilityLabel(Text(accessibilityStatusText))
        .popover(isPresented: $showDetails, arrowEdge: .top) {
            details.presentationCompactAdaptation(.popover)
        }
        .onChange(of: summary) { _, summary in
            if summary != .failed { showDetails = false }
        }
    }

    private var details: some View {
        SyncStatusDetails(isLoading: isLoading, sources: sources, showsLastSynced: lastSynced != .hidden,
                          lastSyncedDate: lastSyncedDate, errorMessage: errorMessage)
    }

    private var lastSyncedDate: Date? {
        switch lastSynced {
        case .schoolData: schoolDataSyncedAt
        case .at(let date): date
        case .hidden: nil
        }
    }

    static func ageText(_ syncedAt: Date?, now: Date) -> String { SyncStatusText.ageText(syncedAt, now: now) }
    static func glyph(_ status: ServerStatus) -> String? { SyncStatusText.glyph(status) }
    static func statusText(_ status: ServerStatus) -> String { SyncStatusText.statusText(status) }
}

/// Keeps the dot of a finished load until it has faded, since a bar item that goes takes its
/// transition with it, and dims the dot of a failure.
private struct FadingStatusDot<Dot: View>: View {
    let isShown: Bool
    let isLoading: Bool
    let hasFailed: Bool
    let isInUse: Bool
    @ViewBuilder let dot: Dot

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tellsOfALoad = false
    @State private var dimmed = false
    @State private var idleTask: Task<Void, Never>?

    private static var fadeSeconds: Double { 0.6 }

    var body: some View {
        Group {
            if isShown || tellsOfALoad {
                dot
                    .opacity(dimmed ? (hasFailed ? 0.5 : 0) : 1)
                    .animation(dimming, value: dimmed)
                    .onAppear(perform: restartIdleTimer)
                    .onChange(of: [isLoading, hasFailed, isInUse]) { restartIdleTimer() }
                    .onDisappear {
                        idleTask?.cancel()
                        tellsOfALoad = false
                    }
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.35), value: isShown || tellsOfALoad)
    }

    private var dimming: Animation? {
        if dimmed, !hasFailed { return .easeInOut(duration: Self.fadeSeconds) }
        return reduceMotion ? nil : .easeInOut(duration: 0.25)
    }

    private func restartIdleTimer() {
        idleTask?.cancel()
        dimmed = false
        if isLoading { tellsOfALoad = true }
        guard !isLoading, !isInUse else { return }
        idleTask = Task {
            try? await AppClock.sleep(until: .now + (hasFailed ? .seconds(1) : .milliseconds(500)))
            guard !Task.isCancelled else { return }
            dimmed = true
            try? await AppClock.sleep(until: .now + .seconds(Self.fadeSeconds))
            guard !Task.isCancelled else { return }
            tellsOfALoad = false
        }
    }
}
