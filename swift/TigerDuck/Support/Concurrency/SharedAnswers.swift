import Foundation

/// Answers kept by key. Callers share a request that is still running, and a failed one leaves the
/// answer kept before it.
@MainActor
final class SharedAnswers<Key: Hashable, Value: Sendable> {
    private var kept: [Key: CachedValue<Value>] = [:]
    private var running: [Key: Task<Value, any Error>] = [:]

    func answer(
        for key: Key, under policy: FreshnessPolicy, now: Date = Date(), ask: @escaping () async throws -> Value
    ) async throws -> Value {
        if let kept = kept[key], !policy.isDue(after: kept.storedAt, now: now) { return kept.value }
        if let task = running[key] { return try await task.value }
        let task = Task { try await ask() }
        running[key] = task
        defer { if running[key] == task { running[key] = nil } }
        let answer = try await task.value
        if running[key] == task { kept[key] = CachedValue(value: answer, storedAt: now) }
        return answer
    }

    func removeAll() {
        kept = [:]
        running = [:]
    }
}
