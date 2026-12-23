#if os(iOS)
import Foundation

/// Sends the read marks that wait when the network comes back or the app opens, with no mail page open.
@MainActor
final class MailSeenSender {
    static let shared = MailSeenSender()

    private let network: NetworkMonitor
    private let session: MailPageSession
    private let delay: @Sendable () async -> Void
    private var networkChanges: StoreObservation?

    /// An open mail page and the background check connect at the same moments and take the marks
    /// with them. NTUST counts each failed login towards a lockout, so this one waits for theirs.
    init(network: NetworkMonitor = .shared, session: MailPageSession? = nil,
         delay: @escaping @Sendable () async -> Void = { try? await AppClock.sleep(until: ContinuousClock.now + MailConstants.seenMarksDelay) }) {
        self.network = network
        self.delay = delay
        self.session = session ?? MailPageSession(closesWhenIdle: true)
        networkChanges = StoreObservation(read: { _ = network.isConnected }, onChange: { [weak self] in self?.send() })
    }

    func send() {
        guard network.isConnected, !session.seenQueue.isEmpty else { return }
        Task {
            await delay()
            await session.sendReadMarks()
        }
    }
}
#endif
