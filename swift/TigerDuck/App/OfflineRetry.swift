/// Refreshes again after a refresh that found no network, once the network is back while the app is
/// in front. Returning to the app may not produce a network change.
@MainActor
final class OfflineRetry {
    var isInFront = false
    private let indicator: any LoadingIndicator
    private var networkChanges: StoreObservation?

    init(
        network: NetworkMonitor = .shared, indicator: any LoadingIndicator = NTUSTSessionManager.shared,
        refresh: @escaping () -> Void
    ) {
        self.indicator = indicator
        networkChanges = StoreObservation(read: { _ = network.isConnected }, onChange: { [weak self] in
            guard let self, network.isConnected, self.isInFront, self.isDue else { return }
            refresh()
        })
    }

    var isDue: Bool { indicator.loadingState == .offline }
}
