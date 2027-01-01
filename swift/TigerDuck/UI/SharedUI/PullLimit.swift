import Foundation

@MainActor
final class PullLimit {
    static let shared = PullLimit()
    static let pulls = 5
    static let window: Duration = .seconds(30)
    static let reachedMessage: LocalizedStringResource = "refresh_too_often_message"

    private var starts: [ContinuousClock.Instant] = []

    func wait(at now: ContinuousClock.Instant) -> Duration? {
        starts.removeAll { now - $0 >= Self.window }
        return starts.count >= Self.pulls ? Self.window - (now - starts[0]) : nil
    }

    func noteStart(at now: ContinuousClock.Instant) { starts.append(now) }
}
