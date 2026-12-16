import SwiftUI

struct BulletinsTitleBar: View {
    @Binding var unreadOnly: Bool
    let unreadShown: [Int]
    let readState: BulletinReadStateStore
    let bulletinsSyncedAt: Date?

    var body: some View {
        PageTitleBar(String(localized: "feature_announcements")) {
            HStack(spacing: TigerDuckTheme.Spacing.lg) {
                SyncStatusDot(servers: [.backend], lastSynced: .at(bulletinsSyncedAt))
                TitleBarUnreadFilter(
                    unreadOnly: $unreadOnly,
                    accessibilityLabel: String(localized: "bulletin_show_unread_only_action"),
                    markAllReadTitle: String(localized: "bulletin_mark_all_read_action"),
                    markAllRead: unreadShown.isEmpty ? nil : { readState.markAllRead(unreadShown) }
                )
            }
        }
    }
}
