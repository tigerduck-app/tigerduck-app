import Defaults
import Foundation

enum ClubIgnoresDocumentMoveMigration {
    private static let doneKey = "ClubIgnoresDocumentMoveMigration.v1.done"

    static func runIfNeeded() {
        guard !AppUserDefaults.standard.bool(forKey: doneKey) else { return }
        defer { AppUserDefaults.standard.set(true, forKey: doneKey) }
        let earlier = Defaults.Key<[String: String]>("ignoredClubActivities", default: [:])
        let days = Defaults[earlier].compactMap { id, day in Int(id).map { ($0, day) } }
        ClubSubscriptions.shared.seedIgnores(
            Dictionary(days, uniquingKeysWith: { first, _ in first }), for: AccountSession.school.currentSignIn
        )
        earlier.reset()
    }
}
