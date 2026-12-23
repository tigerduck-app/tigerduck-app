#if os(iOS)
import Foundation

/// Sends the read marks that wait when the network comes back or the app opens, with no mail page open.
@MainActor
final class MailSeenSender {
    static let shared = MailSeenSender()

    private let network: NetworkMonitor
    private let session: MailPageSession
    private let delay: @MainActor () async -> Void
    private let isLoggingIn: @MainActor () -> Bool
    private var networkChanges: StoreObservation?

    /// An open mail page and the background check connect at the same moments and take the marks
    /// with them. NTUST counts each failed login towards a lockout, so this one waits for theirs.
    init(network: NetworkMonitor = .shared, session: MailPageSession? = nil,
         delay: @escaping @MainActor () async -> Void = { try? await AppClock.sleep(until: ContinuousClock.now + MailConstants.seenMarksDelay) },
         isLoggingIn: @escaping @MainActor () -> Bool = { MailAccountManager.shared.isOpeningSession }) {
        self.network = network
        self.delay = delay
        self.isLoggingIn = isLoggingIn
        self.session = session ?? MailPageSession(closesWhenIdle: true)
        networkChanges = StoreObservation(read: { _ = network.isConnected }, onChange: { [weak self] in self?.send() })
    }

    func send() {
        guard network.isConnected, !session.seenQueue.isEmpty else { return }
        Task {
            repeat { await delay() } while isLoggingIn()
            await session.sendWaitingReadMarks()
        }
    }
}
#endif
