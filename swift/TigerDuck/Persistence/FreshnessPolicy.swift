import Foundation

nonisolated struct FreshnessPolicy: Equatable, Sendable {
    let lifetime: TimeInterval

    func isFresh(storedAt: Date, now: Date = Date()) -> Bool {
        now.timeIntervalSince(storedAt) < lifetime
    }

    /// Whether something last done at `last` is due again: never done, `lifetime` ago, or stamped
    /// ahead of a clock that was set back since.
    func isDue(after last: Date?, now: Date = Date()) -> Bool {
        guard let last else { return true }
        let age = now.timeIntervalSince(last)
        return age >= lifetime || age < 0
    }
}

nonisolated struct CachedValue<Value> {
    let value: Value
    let storedAt: Date

    func fresh(under policy: FreshnessPolicy, now: Date = Date()) -> Value? {
        policy.isFresh(storedAt: storedAt, now: now) ? value : nil
    }
}

extension CachedValue: Sendable where Value: Sendable {}
