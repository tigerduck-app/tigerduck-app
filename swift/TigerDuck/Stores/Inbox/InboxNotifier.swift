import UIKit
import UserNotifications

/// The banner a student sees when a refresh finds news while the app is in use.
enum InboxNotifier {
    static let kind = "inbox"
    /// The page shows its news itself while it is on the screen.
    static var isPageShown = false

    static func notify(_ news: [InboxItem]) {
        guard !isPageShown, UIApplication.shared.applicationState == .active else { return }
        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content(for: news, customNames: CourseStore.shared.loadCourseCustomNamesFlat()), trigger: nil
        )
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }

    /// One banner a refresh, so several items share one that opens the page.
    static func content(for news: [InboxItem], customNames: [String: String]) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.sound = .default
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

    /// The bell keeps what a banner told, so Notification Center does not.
    static func presentation(of userInfo: [AnyHashable: Any]) -> UNNotificationPresentationOptions {
        userInfo["kind"] as? String == kind ? [.banner, .sound] : [.banner, .sound, .list]
    }
}
