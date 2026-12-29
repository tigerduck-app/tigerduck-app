import Defaults
import Foundation

/// The school has no clubs with these ids. A subscription to one, left by a demo account that a
/// relaunch ended, would go to the next account that signs in.
enum DemoClubsPurgeMigration {
    private static let doneKey = "DemoClubsPurgeMigration.v1.done"
    private static let demoIDs = [990001, 990002]

    static func runIfNeeded() {
        guard !AppUserDefaults.standard.bool(forKey: doneKey) else { return }
        defer { AppUserDefaults.standard.set(true, forKey: doneKey) }
        guard var stored = Defaults[.clubSubscriptions].map(ClubSubscriptionsDocument.init(json:)),
              demoIDs.contains(where: { stored.clubs[$0] != nil }) else { return }
        let signIn = AccountSession.school.currentSignIn
        if stored.clubs.keys.allSatisfy(demoIDs.contains), stored.ignored.isEmpty {
            Defaults.reset(.clubSubscriptions, .clubSubscriptionsPushPending)
        } else {
            let stamp = stored.stamp(at: Date())
            for id in demoIDs { stored.unsubscribe(id, at: stamp) }
            Defaults[.clubSubscriptions, for: signIn] = stored.json()
            Defaults[.clubSubscriptionsPushPending, for: signIn] = true
        }
        if !signIn.isDemo { ClubSubscriptions.shared.showStored() }
    }
}
