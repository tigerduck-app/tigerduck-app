import SwiftUI

struct InboxAnnouncement: Hashable {
    let discussionId: Int
    let store: MoodleCourseStore

    var discussion: MoodleDiscussion? {
        store.announcementPages?.list?.discussions.first { $0.id == discussionId }
    }

    @MainActor
    func load() async -> (any Error)? {
        if store.newsForum == nil { await store.refreshForums() }
        guard let pages = store.announcementPages else { return store.forums.failure }
        await pages.refresh()
        return pages.feed.failure
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.discussionId == rhs.discussionId && lhs.store === rhs.store
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(discussionId)
        hasher.combine(ObjectIdentifier(store))
    }
}

struct InboxAnnouncementView: View {
    let announcement: InboxAnnouncement

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var failure: (any Error)?
    @State private var route: MoodleCourseRoute?

    var body: some View {
        Group {
            if let discussion = announcement.discussion {
                MoodleAnnouncementView(store: announcement.store, discussion: discussion) { route = $0 }
            } else {
                ScrollView {
                    MoodleFirstLoadView(failure: failure) { await load() }
                }
                .background(Color.backgroundPrimary)
                .moodleArticleChrome()
            }
        }
        .moodleLinkOpening()
        .navigationDestination(item: $route) { route in
            CourseMoodleDestination(
                route: route, store: announcement.store, courseName: "", path: .constant([]), refresh: {}, openAssignment: { _ in }
            )
        }
        .task {
            guard announcement.discussion == nil else { return }
            await load()
        }
    }

    /// One that is gone from the course's first page is left to Moodle's own page.
    private func load() async {
        failure = nil
        failure = await announcement.load()
        guard failure == nil, !Task.isCancelled, announcement.discussion == nil else { return }
        dismiss()
        await openURL(MoodlePage.discussion(announcement.discussionId))
    }
}
