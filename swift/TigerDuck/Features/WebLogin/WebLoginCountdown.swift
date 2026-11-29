import Foundation

/// The clocks the page counts down on: `now` and `sleep` on one that never jumps, and `wallNow` for
/// an answer that gives only `expires_at`.
nonisolated struct WebLoginClock {
    var now: () -> ContinuousClock.Instant
    var sleep: (ContinuousClock.Instant) async throws -> Void
    var wallNow: () -> Date

    static var live: WebLoginClock {
        WebLoginClock(now: { .now }, sleep: { try await AppClock.sleep(until: $0) }, wallNow: { Date() })
    }
}

/// A pairing's countdown, from the seconds it had left when it was inspected: sooner rather than
/// later, and on a clock that never jumps, so no device time is compared with the backend's. Without
/// them it counts to `expires_at` by the wall clock.
@MainActor
final class WebLoginCountdown {
    private let deadline: ContinuousClock.Instant
    private let clock: WebLoginClock
    private var ticker: Task<Void, Never>?

    init?(_ pairing: WebPairing, askedAt asked: ContinuousClock.Instant, clock: WebLoginClock) {
        if let seconds = pairing.expiresIn {
            deadline = asked + .seconds(seconds)
        } else if let end = pairing.expiresAt {
            deadline = clock.now() + .seconds(end.timeIntervalSince(clock.wallNow()))
        } else {
            return nil
        }
        self.clock = clock
    }

    var secondsLeft: Int {
        let left = clock.now().duration(to: deadline)
        guard left > .zero else { return 0 }
        let (seconds, attoseconds) = left.components
        return Int(seconds) + (attoseconds > 0 ? 1 : 0)
    }

    /// Calls `tick` as each whole second passes, down to zero.
    func start(_ tick: @escaping (Int) -> Void) {
        stop()
        ticker = Task { [clock, deadline] in
            var left = secondsLeft
            while left > 0 {
                do {
                    try await clock.sleep(deadline - .seconds(left - 1))
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
                left = secondsLeft
                tick(left)
            }
        }
    }

    func stop() {
        ticker?.cancel()
        ticker = nil
    }
}
