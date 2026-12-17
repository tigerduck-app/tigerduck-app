import SwiftUI

struct MoodleAnnouncementsView: View {
    let store: MoodleCourseStore
    let policy: VisualStylePolicy
    let open: (MoodleCourseRoute) -> Void

    var body: some View {
        announcements.loadingReveal()
    }

    @ViewBuilder
    private var announcements: some View {
        if let pages = store.announcementPages {
            MoodleDiscussionsView(
                pages: pages,
                title: String(localized: "feature_announcements"),
                page: store.newsForum.map { MoodlePage.forum(cmid: $0.cmid) },
                policy: policy
            ) { open(.announcement($0)) }
        } else {
            ScrollView {
                if store.announcementsAwaitFirstLoad {
                    MoodleFirstLoadView(
                        failure: store.forums.isRefreshing ? nil : store.forums.failure,
                        layout: .cards(),
                        retry: { await store.refreshForums() }
                    )
                }
            }
            .background(Color.backgroundPrimary)
            .moodleListChrome(
                title: String(localized: "feature_announcements"),
                page: nil,
                load: store.forums.load,
                refresh: { await store.refreshForums() }
            )
            .moodleAutoRefresh(every: store.forums.ttl, fetchedAt: { store.forumsFetchedAt }) {
                await store.refreshForums()
            }
        }
    }
}
