import Foundation
import os

/// Whether the app is asking Moodle for something, for work that waits its turn.
nonisolated final class MoodleTraffic: Sendable {
    static let shared = MoodleTraffic()

    private struct State {
        var running = 0
        var endedAt = ContinuousClock.now
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    func track<T>(_ request: () async throws -> T) async rethrows -> T {
        state.withLock { $0.running += 1 }
        defer {
            state.withLock {
                $0.running -= 1
                $0.endedAt = .now
            }
        }
        return try await request()
    }

    func waitUntilIdle(
        for quiet: Duration,
        sleep: @Sendable (Duration) async -> Void = { try? await AppClock.sleep(until: ContinuousClock.now + $0) }
    ) async {
        while !Task.isCancelled {
            let wait = state.withLock { $0.running > 0 ? quiet : quiet - (ContinuousClock.now - $0.endedAt) }
            guard wait > .zero else { return }
            await sleep(wait)
        }
    }
}
