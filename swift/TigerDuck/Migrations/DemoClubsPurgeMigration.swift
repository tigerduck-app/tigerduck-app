import Defaults
import Foundation

/// Until its clubs had the school's own ids, the demo account stored its subscriptions, and one
/// ended by a relaunch would now hand them to the next account.
enum DemoClubsPurgeMigration {
    private static let doneKey = "DemoClubsPurgeMigration.v1.done"

    static func runIfNeeded() {
        guard !AppUserDefaults.standard.bool(forKey: doneKey) else { return }
        defer { AppUserDefaults.standard.set(true, forKey: doneKey) }
        guard let stored = Defaults[.clubSubscriptions].map(ClubSubscriptionsDocument.init(json:)),
              [990001, 990002].contains(where: { stored.clubs[$0] != nil }) else { return }
        Defaults.reset(.clubSubscriptions, .clubSubscriptionsPushPending)
        if !AccountSession.school.currentSignIn.isDemo { ClubSubscriptions.shared.showStored() }
    }
}
