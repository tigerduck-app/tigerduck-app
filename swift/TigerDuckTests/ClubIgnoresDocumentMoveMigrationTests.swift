import Defaults
import Foundation
import Testing
@testable import TigerDuck

private let doneKey = "ClubIgnoresDocumentMoveMigration.v1.done"

@MainActor
struct ClubIgnoresDocumentMoveMigrationTests {
    private static let earlier = Defaults.Key<[String: String]>("ignoredClubActivities", default: [:])

    @Test("The ignores an earlier build kept go into the club document as older than any change, are marked unsent, and the old key goes")
    func earlierIgnoresMoveIntoTheDocument() async {
        await withExclusiveRealDefaults {
            let saved = UserDefaults.standard.object(forKey: doneKey)
            defer {
                if let saved {
                    UserDefaults.standard.set(saved, forKey: doneKey)
                } else {
                    UserDefaults.standard.removeObject(forKey: doneKey)
                }
                Self.earlier.reset()
                ClubSubscriptions.shared.forget()
            }
            UserDefaults.standard.removeObject(forKey: doneKey)
            ClubSubscriptions.shared.forget()
            Defaults[Self.earlier] = ["7": "2099-01-05", "x": "2099-01-06"]

            ClubIgnoresDocumentMoveMigration.runIfNeeded()

            let document = ClubSubscriptions.shared.document
            #expect(document.ignored == [
                7: .init(value: .init(isIgnored: true, day: "2099-01-05"), at: DocumentStamp(Date(timeIntervalSince1970: 0))),
            ])
            #expect(ClubSubscriptions.shared.ignoredActivities == [7: "2099-01-05"])
            #expect(ClubSubscriptions.shared.hasUnsentChanges)
            #expect(UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?["ignoredClubActivities"] == nil)
            #expect(UserDefaults.standard.bool(forKey: doneKey))

            var stopped = ClubSubscriptionsDocument()
            stopped.setIgnored(true, activity: 7, day: "2099-01-05", at: ClubSubscriptionsDocumentTests.at(0))
            stopped.setIgnored(false, activity: 7, day: "2099-01-05", at: ClubSubscriptionsDocumentTests.at(1))
            #expect(ClubSubscriptionsDocument.merged(local: document, server: stopped).ignored[7]?.value.isIgnored == false)

            ClubSubscriptions.shared.setIgnored(false, activity: 7, day: "2099-01-05", for: testSignIn)
            UserDefaults.standard.removeObject(forKey: doneKey)
            Defaults[Self.earlier] = ["7": "2099-01-05"]
            ClubIgnoresDocumentMoveMigration.runIfNeeded()
            #expect(ClubSubscriptions.shared.document.ignored[7]?.value.isIgnored == false)

            Defaults[Self.earlier] = ["8": "2099-01-05"]
            ClubIgnoresDocumentMoveMigration.runIfNeeded()
            #expect(ClubSubscriptions.shared.document.ignored.keys.sorted() == [7])
        }
    }
}
