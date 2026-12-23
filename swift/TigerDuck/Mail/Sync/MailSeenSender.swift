#if os(iOS)
import Foundation

/// Sends the read marks that wait when the network comes back or the app opens, with no mail page open.
@MainActor
final class MailSeenSender {
    static let shared = MailSeenSender()

    private let network: NetworkMonitor
    private let session: MailPageSession
    private var networkChanges: StoreObservation?

    init(network: NetworkMonitor = .shared, session: MailPageSession? = nil) {
        self.network = network
        self.session = session ?? MailPageSession(closesWhenIdle: true)
        networkChanges = StoreObservation(read: { _ = network.isConnected }, onChange: { [weak self] in self?.send() })
    }

    func send() {
        guard network.isConnected, !session.seenQueue.isEmpty else { return }
        Task { await session.sendReadMarks() }
    }
}
#endif
