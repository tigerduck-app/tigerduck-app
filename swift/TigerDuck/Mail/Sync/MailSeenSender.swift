#if os(iOS)
import Foundation

/// Sends the read marks that wait when the network comes back or the app opens, with no mail page open.
@MainActor
final class MailSeenSender {
    static let shared = MailSeenSender()

    private let network: NetworkMonitor
    private let session: MailPageSession
    private let delay: @MainActor () async -> Void
    private let logins: @MainActor () -> MailLogins
    private var networkChanges: StoreObservation?

    /// An open mail page and the background check connect at the same moments and take the marks
    /// with them. NTUST counts each failed login towards a lockout, so this one waits for theirs, and
    /// logs in only when none did meanwhile and the last one was answered.
    init(network: NetworkMonitor = .shared, session: MailPageSession? = nil,
         delay: @escaping @MainActor () async -> Void = { try? await AppClock.sleep(until: ContinuousClock.now + MailConstants.seenMarksDelay) },
         logins: @escaping @MainActor () -> MailLogins = { MailAccountManager.shared.logins }) {
        self.network = network
        self.delay = delay
        self.logins = logins
        self.session = session ?? MailPageSession(closesWhenIdle: true)
        networkChanges = StoreObservation(read: { _ = network.isConnected }, onChange: { [weak self] in self?.send() })
    }

    @discardableResult
    func send() -> Task<Void, Never>? {
        guard network.isConnected, !session.seenQueue.isEmpty else { return nil }
        let endedBefore = logins().ended
        return Task {
            repeat { await delay() } while logins().underWay > 0
            guard logins().ended == endedBefore, !logins().lastWentUnanswered else { return }
            await session.sendWaitingReadMarks()
        }
    }
}
#endif
