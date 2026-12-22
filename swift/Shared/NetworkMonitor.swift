import Foundation
import Network
import Observation
import os

@Observable
@MainActor
final class NetworkMonitor {
    static let shared = NetworkMonitor()

    enum ProbeAnswer: Sendable {
        case reached, blocked, unanswered
    }

    private(set) var isConnected = false
    /// Low Data Mode, which background downloads such as School Mail's search index pause for.
    private(set) var isConstrained = false

    private let monitor = NWPathMonitor()
    private let probe: @Sendable () async -> ProbeAnswer
    private static let logger = Logger(
        subsystem: "org.ntust.app.TigerDuck",
        category: "Network.Monitor"
    )

    /// Apple's captive-portal probe, over HTTPS so ATS needs no `NSExceptionDomains` entry for
    /// plain HTTP. The body must contain the literal `Success` token to pass.
    private static let captiveProbeURL = URL(string: "https://captive.apple.com/hotspot-detect.html")!
    private static let captiveProbeSuccessToken = "Success"
    private static let captiveProbeTimeout: TimeInterval = 3

    /// User-Agent matching Apple's own CaptiveNetworkSupport probe.
    /// Some captive portals filter the probe response by UA (whitelist
    /// the iOS CaptiveNetworkAgent string, reject unknown agents with
    /// 403/RST); using Apple's UA avoids that class of false-positive
    /// 'no internet' verdict.
    private static let captiveProbeUserAgent = "CaptiveNetworkSupport/1.0 wispr"

    private var pathIsSatisfied = false
    private var foundReachableAt: Date?
    private let reachableLifetime: TimeInterval
    private var inFlightProbe: Task<Bool, Never>?

    private var probeEpoch: UInt64 = 0

    @ObservationIgnored private lazy var pathUpdated = StateSignal(false)

    private static let firstPathUpdateTimeout: Duration = .milliseconds(500)

    nonisolated init(
        followsSystemPath: Bool = true, reachableLifetime: TimeInterval = 30,
        probe: @escaping @Sendable () async -> ProbeAnswer = { await NetworkMonitor.askCaptiveProbe() }
    ) {
        self.probe = probe
        self.reachableLifetime = reachableLifetime
        guard followsSystemPath else { return }
        monitor.pathUpdateHandler = { [weak self] path in
            let satisfied = path.status == .satisfied
            let constrained = path.isConstrained
            Task { @MainActor [weak self] in self?.pathChanged(satisfied: satisfied, constrained: constrained) }
        }
        monitor.start(queue: DispatchQueue(label: "dev.tigerduck.NetworkMonitor"))
    }

    func pathChanged(satisfied: Bool, constrained: Bool = false) {
        probeEpoch &+= 1
        foundReachableAt = nil
        inFlightProbe?.cancel()
        inFlightProbe = nil
        pathUpdated.value = true
        pathIsSatisfied = satisfied
        if isConnected != satisfied { isConnected = satisfied }
        if isConstrained != constrained { isConstrained = constrained }
    }

    /// The system's path alone never makes the device offline: it can stay unsatisfied while
    /// requests get through. Then a probe that got through counts, and one left unanswered does not.
    func isReachable() async -> Bool {
        await pathUpdated.wait(until: { $0 }, deadline: ContinuousClock.now + Self.firstPathUpdateTimeout)

        if let foundReachableAt, Date().timeIntervalSince(foundReachableAt) < reachableLifetime { return true }

        let epoch = probeEpoch
        let task = inFlightProbe ?? Task { @MainActor [weak self, probe] in
            let answer = await probe()
            guard let self, self.probeEpoch == epoch else { return false }
            self.inFlightProbe = nil
            let reachable = answer == .reached || (answer == .unanswered && self.pathIsSatisfied)
            let connected = self.pathIsSatisfied || reachable
            if self.isConnected != connected { self.isConnected = connected }
            self.foundReachableAt = reachable ? Date() : nil
            return reachable
        }
        inFlightProbe = task
        let reachable = await task.value
        return probeEpoch == epoch ? reachable : await isReachable()
    }

    private static func askCaptiveProbe() async -> ProbeAnswer {
        var request = URLRequest(url: captiveProbeURL)
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.timeoutInterval = captiveProbeTimeout
        request.setValue(captiveProbeUserAgent, forHTTPHeaderField: "User-Agent")
        request.httpShouldHandleCookies = false

        do {
            let (data, response) = try await URLSession.shared.data(
                for: request,
                delegate: NoRedirectProbeDelegate(),
            )
            guard let http = response as? HTTPURLResponse else {
                logger.info("captive probe: non-HTTP response")
                return .blocked
            }
            guard http.statusCode == 200 else {
                logger.info("captive probe: unexpected status \(http.statusCode, privacy: .public)")
                return .blocked
            }
            guard let body = String(data: data, encoding: .utf8),
                  body.contains(captiveProbeSuccessToken) else {
                logger.info("captive probe: body missing success token, captive portal likely")
                return .blocked
            }
            return .reached
        } catch let urlError as URLError where Self.isTLSError(urlError.code) {
            logger.info("captive probe: TLS error \(urlError.code.rawValue, privacy: .public), captive portal likely")
            return .blocked
        } catch {
            logger.info("captive probe unanswered (\(error.localizedDescription, privacy: .private))")
            return .unanswered
        }
    }

    private static func isTLSError(_ code: URLError.Code) -> Bool {
        switch code {
        case .secureConnectionFailed,
             .serverCertificateUntrusted,
             .serverCertificateHasBadDate,
             .serverCertificateHasUnknownRoot,
             .serverCertificateNotYetValid,
             .clientCertificateRejected,
             .clientCertificateRequired:
            return true
        default:
            return false
        }
    }
}

private final class NoRedirectProbeDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
