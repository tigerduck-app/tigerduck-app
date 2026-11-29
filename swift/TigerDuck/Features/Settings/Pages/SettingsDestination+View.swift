import SwiftUI

extension SettingsDestination {
    @ViewBuilder var view: some View {
        // The tab editor is a sheet with a navigation stack of its own, inside which it hosts its marks.
        if self == .tabEditor { screen } else { screen.settingsDestination(self) }
    }

    @ViewBuilder private var screen: some View {
        switch self {
        case .page(let page): page.view
        case .notificationPermissions: NotificationPermissionSettingsView()
        case .liveActivity: AppDestination { LiveActivitySettingsView(store: $0.liveActivity.preferences) }
        case .assignmentReminders: AppDestination { AssignmentReminderSettingsView(store: $0.liveActivity.preferences) }
        case .classReminders: AppDestination { ClassReminderSettingsView(store: $0.liveActivity.preferences) }
        case .mailNotifications: MailNotificationSettingsView()
        case .tigerSync: CloudSyncSettingsView()
        case .syncContent: SyncContentSettingsView()
        case .appIcon: AppIconSettingsView()
        case .apiEndpoint: DebugEndpointView()
        case .storage: StorageSettingsView()
        case .tabEditor: TabEditorView()
        case .courseNameSize: FontSizeSettingsView()
        }
    }
}

extension View {
    /// The screen `destination` names: its marks are named on it, and a search result being opened
    /// through it opens its next screen here, or scrolls to its row and flashes it.
    func settingsDestination(_ destination: SettingsDestination) -> some View {
        modifier(SettingsDestinationHost(destination: destination))
    }
}

private struct SettingsDestinationHost: ViewModifier {
    let destination: SettingsDestination
    @Environment(SettingsJump.self) private var jump: SettingsJump?
    @State private var next: SettingsDestination?

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content
                .environment(\.settingsDestination, destination)
                .environment(\.settingsScroll, proxy)
                .onAppear { arrive(scrolling: proxy) }
                .onDisappear { jump?.left(destination) }
        }
        .navigationDestination(item: $next) { $0.view.environment(jump) }
    }

    private func arrive(scrolling proxy: ScrollViewProxy) {
        guard let jump, let target = jump.target, let index = target.route.firstIndex(of: destination) else { return }
        if index + 1 < target.route.count {
            next = target.route[index + 1]
        } else {
            jump.target = nil
            jump.flash(target.mark, scrolling: proxy)
        }
    }
}
