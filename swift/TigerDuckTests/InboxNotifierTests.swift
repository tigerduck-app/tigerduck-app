#if os(iOS)
import Foundation
import Testing
import UserNotifications
@testable import TigerDuck

@MainActor
struct InboxNotifierTests {
    private static func item(_ content: InboxItem.Content, _ title: String, at offset: TimeInterval = 0) -> InboxItem {
        InboxItem(
            content: content, title: title, course: InboxItem.Course(moodleId: 7, courseNo: "ZZ0000001", name: "Algebra"),
            detail: "A+", date: Date(timeIntervalSince1970: 1_800_000_000 + offset)
        )
    }

    private static func tapped(_ content: UNNotificationContent) -> DeepLink? {
        let router = AppRouter()
        router.openNotification(content.userInfo) { [] }
        return router.pendingDeepLink
    }

    @Test("one item is told with its kind and course, never its grade, and a tap opens it", arguments: [
        InboxItem.Content.announcement(discussionId: 1), .assignment(id: 2, cmId: 20), .graded(assignmentId: 2, cmId: 20),
        .termGrade(term: "1151", courseNo: "ZZ0000001"),
    ])
    func one(content: InboxItem.Content) {
        let banner = InboxNotifier.content(for: [Self.item(content, "HW")], customNames: ["ZZ0000001": "Maths"])
        #expect(banner.title == "HW")
        #expect(banner.body == "\(String(localized: content.nameKey)) · Maths")
        #expect(Self.tapped(banner) == .inbox(content))
    }

    @Test("several items share a banner, the newest first, and a tap opens the page")
    func several() {
        let banner = InboxNotifier.content(
            for: [Self.item(.assignment(id: 1, cmId: 1), "Old"), Self.item(.assignment(id: 2, cmId: 2), "New", at: 5)], customNames: [:]
        )
        #expect(banner.title == String(localized: "inbox_title"))
        #expect(banner.body == "New\nOld")
        #expect(Self.tapped(banner) == .inbox(nil))
    }

    @Test("Notification Center keeps every banner but those the page lists")
    func presentation() {
        #expect(!InboxNotifier.presentation(of: ["kind": InboxNotifier.kind]).contains(.list))
        #expect(InboxNotifier.presentation(of: ["kind": MailConstants.notificationKind]).contains(.list))
    }
}
#endif
