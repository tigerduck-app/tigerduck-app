import Defaults
import Foundation
import Testing
@testable import TigerDuck

private let doneKey = "DemoClubsPurgeMigration.v1.done"

@MainActor
struct DemoClubsPurgeMigrationTests {
    @Test("subscriptions the demo stored under ids of its own go, and what an account stored stays with its unsent mark", arguments: [
        ([990001, 990002], [], []), ([990001, 990002], [991001], []), ([990001, 990002], [991002, 5120], []),
        ([990001, 41, 990002, 139], [991001], [41, 139]), ([41, 139], [], [41, 139]),
    ] as [([Int], [Int], [Int])])
    func purge(stored: [Int], ignored: [Int], left: [Int]) async {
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
            for id in ignored { subscriptions.setIgnored(true, activity: id, day: "2099-01-05", for: testSignIn) }
            let accountIgnored = ignored.filter { $0 == 5120 }
            let isAccounts = !left.isEmpty || !accountIgnored.isEmpty

            DemoClubsPurgeMigration.runIfNeeded()

            #expect(subscriptions.subscribedIDs == left)
            #expect(Array(subscriptions.document.ignored.keys) == accountIgnored)
            #expect((subscriptions.document.order == nil) == left.isEmpty, "the demo's order would replace the one the server keeps")
            #expect((Defaults[.clubSubscriptions] != nil) == isAccounts)
            #expect(subscriptions.hasUnsentChanges == isAccounts)
            #expect(UserDefaults.standard.bool(forKey: doneKey))
        }
    }
}
