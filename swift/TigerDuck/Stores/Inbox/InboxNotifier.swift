import Defaults
import UIKit
import UserNotifications

enum InboxNotifier {
    static let kind = "inbox"
    /// The page shows its news itself while it is on the screen.
    static var isPageShown = false
    /// Done once iOS has every notification, which a suspended app would not hand over.
    private(set) static var delivery: Task<Void, Never>?

    static var isOn: Bool { Defaults[.inboxNotifications] }

    /// Whether to look for news while the app is closed. The list of an account that asked for none
    /// yet, as after a sign-out or in the demo, has no last read.
    static var wantsBackgroundCheck: Bool {
        InboxStore.shared.loadIfUnread()
        return isOn && InboxStore.shared.document.lastRead(of: .moodleNotifications) != nil
    }

    static func notify(_ news: [InboxItem]) {
        guard tells(isOn: isOn, isPageShown: isPageShown, isAppInUse: UIApplication.shared.applicationState == .active) else { return }
        let customNames = UIApplication.shared.isProtectedDataAvailable
            ? CourseStore.shared.loadCourseCustomNamesFlat() : InboxStore.shared.document.customNames
        let request = UNNotificationRequest(
            identifier: UUID().uuidString, content: content(for: news, customNames: customNames), trigger: nil
        )
        delivery = Task { [earlier = delivery] in
            await earlier?.value
            try? await UNUserNotificationCenter.current().add(request)
        }
    }

    static func tells(isOn: Bool, isPageShown: Bool, isAppInUse: Bool) -> Bool {
        isOn && !(isPageShown && isAppInUse)
    }

    static func removeDelivered(from center: any DeliveredNotificationCenter = UNUserNotificationCenter.current()) async {
        await delivery?.value
        let told = await center.deliveredNotificationDetails().filter { $0.userInfo["kind"] as? String == kind }
        center.removeDeliveredNotifications(withIdentifiers: told.map(\.identifier))
    }

    /// One banner a refresh, so several items share one that opens the page.
    static func content(for news: [InboxItem], customNames: [String: String]) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.sound = .default
        content.threadIdentifier = kind
        content.userInfo = ["kind": kind]
        if news.count == 1, let item = news.first {
            content.title = item.title
            content.body = item.subtitle(customNames: customNames)
            content.userInfo["item"] = try? JSONEncoder().encode(item.content)
        } else {
            content.title = String(localized: "inbox_title")
            content.body = news.sorted { $0.date > $1.date }.map(\.title).joined(separator: "\n")
        }
        return content
    }

    static func link(from userInfo: [AnyHashable: Any]) -> DeepLink? {
        guard userInfo["kind"] as? String == kind else { return nil }
        let item = (userInfo["item"] as? Data).flatMap { try? JSONDecoder().decode(InboxItem.Content.self, from: $0) }
        return .inbox(item)
    }

    /// A push that arrived while the app is in use. One about pen pals has their list read again.
    static func arrived(_ userInfo: [AnyHashable: Any], for signIn: SignIn) -> UNNotificationPresentationOptions {
        if let kind = userInfo["kind"] as? String, PenPalPush.kinds.contains(kind) { SchoolRefresh.penPals(for: signIn) }
        return presentation(of: userInfo)
    }

    /// The bell keeps what a banner told while the app is in use, so Notification Center does not.
    static func presentation(of userInfo: [AnyHashable: Any]) -> UNNotificationPresentationOptions {
        let isKept = (userInfo["kind"] as? String).map { $0 == kind || PenPalPush.kinds.contains($0) } ?? false
        return isKept ? [.banner, .sound] : [.banner, .sound, .list]
    }
}
