import Defaults
import Foundation

/// The school has no clubs or activities with these ids. A subscription to one, left by a demo account that a
/// relaunch ended, would go to the next account that signs in.
enum DemoClubsPurgeMigration {
    private static let doneKey = "DemoClubsPurgeMigration.v1.done"
    private static let demoClubs = [990001, 990002]
    private static let demoActivities = [991001, 991002]

    static func runIfNeeded() {
        guard !AppUserDefaults.standard.bool(forKey: doneKey) else { return }
        defer { AppUserDefaults.standard.set(true, forKey: doneKey) }
        guard var stored = Defaults[.clubSubscriptions].map(ClubSubscriptionsDocument.init(json:)),
              demoClubs.contains(where: { stored.clubs[$0] != nil }) else { return }
        let signIn = AccountSession.school.currentSignIn
        for id in demoActivities { stored.ignored[id] = nil }
        if stored.order?.value.allSatisfy(demoClubs.contains) == true { stored.order = nil }
        if stored.clubs.keys.allSatisfy(demoClubs.contains), stored.ignored.isEmpty {
            Defaults.reset(.clubSubscriptions, .clubSubscriptionsPushPending)
        } else {
            let stamp = stored.stamp(at: Date())
            for id in demoClubs { stored.unsubscribe(id, at: stamp) }
            Defaults[.clubSubscriptions, for: signIn] = stored.json()
            Defaults[.clubSubscriptionsPushPending, for: signIn] = true
        }
        if !signIn.isDemo { ClubSubscriptions.shared.showStored() }
    }
}
