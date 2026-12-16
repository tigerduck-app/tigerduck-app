import SwiftUI

struct BulletinsToolbar: ToolbarContent {
    @Binding var unreadOnly: Bool
    let unreadShown: [Int]
    let readState: BulletinReadStateStore
    let bulletinsSyncedAt: Date?

    var body: some ToolbarContent {
        SyncStatusDotToolbarItem { SyncStatusDot(servers: [.backend], lastSynced: .at(bulletinsSyncedAt)) }
        ToolbarItem(placement: .topBarTrailing) {
            UnreadFilterButton(
                unreadOnly: $unreadOnly,
                accessibilityLabel: String(localized: "bulletin_show_unread_only_action"),
                markAllReadTitle: String(localized: "bulletin_mark_all_read_action"),
                markAllRead: unreadShown.isEmpty ? nil : { readState.markAllRead(unreadShown) }
            ) {
                Image(systemName: $0).symbolRenderingMode(.hierarchical)
            }
        }
    }
}
