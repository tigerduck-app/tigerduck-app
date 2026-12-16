import Foundation
import Testing
@testable import TigerDuck

struct FreshnessPolicyTests {
    @Test("a cached answer is fresh until its lifetime has passed")
    func freshUntilTheLifetimePasses() {
        let stored = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let policy = FreshnessPolicy(lifetime: 60)

        #expect(policy.isFresh(storedAt: stored, now: stored.addingTimeInterval(59)))
        #expect(!policy.isFresh(storedAt: stored, now: stored.addingTimeInterval(60)))
        #expect(CachedValue(value: 1, storedAt: stored).fresh(under: policy, now: stored.addingTimeInterval(30)) == 1)
        #expect(CachedValue(value: 1, storedAt: stored).fresh(under: policy, now: stored.addingTimeInterval(61)) == nil)
    }

    @Test("something is due again when never done, once its lifetime has passed, or after the clock was set back")
    func dueAgain() {
        let last = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let policy = FreshnessPolicy(lifetime: 60)

        #expect(policy.isDue(after: nil, now: last))
        #expect(!policy.isDue(after: last, now: last))
        #expect(!policy.isDue(after: last, now: last.addingTimeInterval(59)))
        #expect(policy.isDue(after: last, now: last.addingTimeInterval(60)))
        #expect(policy.isDue(after: last, now: last.addingTimeInterval(-1)))
    }
}
