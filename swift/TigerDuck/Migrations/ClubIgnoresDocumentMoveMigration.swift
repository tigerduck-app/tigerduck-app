import Defaults
import Foundation

enum ClubIgnoresDocumentMoveMigration {
    private static let doneKey = "ClubIgnoresDocumentMoveMigration.v1.done"

    static func runIfNeeded() {
        guard !AppUserDefaults.standard.bool(forKey: doneKey) else { return }
        defer { AppUserDefaults.standard.set(true, forKey: doneKey) }
        let earlier = Defaults.Key<[String: String]>("ignoredClubActivities", default: [:])
        // Older than every change, so that a stop another device made since wins.
        let before = DocumentStamp(Date(timeIntervalSince1970: 0))
        var held = ClubSubscriptionsDocument()
        for (key, day) in Defaults[earlier] {
            guard let id = Int(key) else { continue }
            held.ignored[id] = StampedValue(value: .init(isIgnored: true, day: day), at: before)
        }
        ClubSubscriptions.shared.merge(held, for: AccountSession.school.currentSignIn)
        earlier.reset()
    }
}
