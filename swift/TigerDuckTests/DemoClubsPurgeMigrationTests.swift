import Defaults
import Foundation
import Testing
@testable import TigerDuck

private let doneKey = "DemoClubsPurgeMigration.v1.done"

@MainActor
struct DemoClubsPurgeMigrationTests {
    @Test("subscriptions the demo stored under ids of its own go, and an account's stay with their unsent mark", arguments: [
        ([990001, 990002], []), ([990001, 41, 990002, 139], [41, 139]), ([41, 139], [41, 139]),
    ])
    func purge(stored: [Int], left: [Int]) async {
        await withExclusiveRealDefaults {
            let saved = UserDefaults.standard.object(forKey: doneKey)
            let subscriptions = ClubSubscriptions.shared
            defer {
                UserDefaults.standard.set(saved, forKey: doneKey)
                subscriptions.forget()
            }
            UserDefaults.standard.removeObject(forKey: doneKey)
            subscriptions.forget()
            for id in stored { subscriptions.subscribe(id, for: testSignIn) }

            DemoClubsPurgeMigration.runIfNeeded()

            #expect(subscriptions.subscribedIDs == left)
            #expect((Defaults[.clubSubscriptions] == nil) == left.isEmpty)
            #expect(subscriptions.hasUnsentChanges == !left.isEmpty)
            #expect(UserDefaults.standard.bool(forKey: doneKey))
        }
    }
}
