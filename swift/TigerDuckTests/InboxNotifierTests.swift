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
    func one(content: InboxItem.Content) throws {
        let banner = InboxNotifier.content(for: [Self.item(content, "HW")], customNames: ["ZZ0000001": "Maths"])
        #expect(banner.title == "HW")
        #expect(banner.body == "\(String(localized: try #require(content.nameKey))) · Maths")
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

    @Test("news is told unless the switch is off or the page on the screen shows it", arguments: [
        (true, false, true, true), (true, false, false, true), (true, true, false, true), (true, true, true, false),
        (false, false, true, false), (false, false, false, false),
    ])
    func tells(isOn: Bool, isPageShown: Bool, isAppInUse: Bool, told: Bool) {
        #expect(InboxNotifier.tells(isOn: isOn, isPageShown: isPageShown, isAppInUse: isAppInUse) == told)
    }

    @Test("a tap on a pen pal push opens the requests, or the pen pals", arguments: [
        (PenPalPush.request, PenPalsPage.requests), (PenPalPush.paired, nil),
    ])
    func penPalPush(kind: String, page: PenPalsPage?) {
        let router = AppRouter()
        router.openNotification(["kind": kind, "pairing_id": UUID().uuidString]) { [] }
        #expect(router.pendingDeepLink == .penPals(page))
    }

    @Test("the page clears its own notifications and no other")
    func removesItsOwn() async {
        let center = DeliveredNotificationsStub([
            ("a", InboxNotifier.kind, InboxNotifier.content(for: [Self.item(.assignment(id: 1, cmId: 1), "HW")], customNames: [:]).userInfo),
            ("b", MailConstants.notificationThread, ["kind": MailConstants.notificationKind]),
            ("c", "", [:]),
        ])
        await InboxNotifier.removeDelivered(from: center)
        #expect(center.delivered.map(\.identifier) == ["b", "c"])
    }

    @Test("Notification Center keeps every banner but those the page lists")
    func presentation() {
        for kind in [InboxNotifier.kind, PenPalPush.request, PenPalPush.paired] {
            #expect(!InboxNotifier.presentation(of: ["kind": kind]).contains(.list))
        }
        #expect(InboxNotifier.presentation(of: ["kind": MailConstants.notificationKind]).contains(.list))
    }
}
#endif
