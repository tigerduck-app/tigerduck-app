import Foundation
import Observation

/// One TigerDuck Web sign-in on this device: the scanner, the pairing for the student to read, and
/// their decision, sent once. A link opens it with its code; none starts with the scanner. Nothing
/// is sent without a sign-in of `access`'s, and nothing at all for the demo.
@MainActor
@Observable
final class WebLoginModel: Identifiable {
    private(set) var step: WebLoginStep
    private(set) var notice: WebLoginScannerNotice? = nil
    /// Another sign-in request came while this one was shown; it opens once this page is closed.
    private(set) var newerWaiting = false
    /// Opened by Settings' scanner, which an end can go back to.
    let fromScanner: Bool
    @ObservationIgnored private let pairings: any WebPairings
    @ObservationIgnored private let access: WebLoginAccess
    @ObservationIgnored private let clock: WebLoginClock
    @ObservationIgnored private var code: WebLoginCode? = nil
    @ObservationIgnored private var call: Task<Void, Never>? = nil
    @ObservationIgnored private var countdown: WebLoginCountdown? = nil

    init(pairings: any WebPairings, access: WebLoginAccess, link: WebLoginLink?, clock: WebLoginClock = .live) {
        self.pairings = pairings
        self.access = access
        self.clock = clock
        fromScanner = link == nil
        switch access {
        case .notSignedIn: step = .notSignedIn
        case .demo: step = .demo
        case .signedIn: step = link == nil ? .scanning : .loading
        }
        if case .signedIn = access, let link { open(link) }
    }

    /// Whether a pairing is on its way to the page or on it. A newer request must not take the
    /// page's place then, or a tap meant for this number would go to another's.
    var holdsPairing: Bool { step == .loading || step.asking != nil }

    /// A QR code the scanner read: a sign-in link is taken, another share link or a sign-in link
    /// without a code gets a notice, and anything else is passed over, so scanning goes on.
    func scanned(_ text: String) -> Bool {
        guard step == .scanning, notice == nil else { return false }
        switch WebLoginLink(text) {
        case .code(let code):
            open(.code(code))
        case .invalid:
            notice = .invalidCode
        case nil:
            guard WebLoginLink.isShareLink(text) else { return false }
            notice = .notWebLogin
        }
        return true
    }

    func dismissNotice() {
        notice = nil
    }

    /// Back to the scanner from an end, for a page Settings' scanner opened.
    func scanAgain() {
        guard fromScanner, !isBusy else { return }
        stopCountdown()
        code = nil
        step = .scanning
    }

    func approve() { decide(.approve) }

    func deny() { decide(.deny) }

    /// The inspection again, after it got no answer.
    func retry() {
        if case .failed = step { inspect() }
    }

    func newerRequestWaiting() {
        newerWaiting = true
    }

    /// The page closed: nothing more is sent, and an answer still on its way changes nothing.
    func close() {
        call?.cancel()
        call = nil
        stopCountdown()
    }

    private var isBusy: Bool { step == .loading || step.asking?.sending != nil }

    private func open(_ link: WebLoginLink) {
        switch link {
        case .invalid: step = .ended(.invalidCode)
        case .code(let code):
            self.code = code
            inspect()
        }
    }

    private func inspect() {
        guard case .signedIn(let signIn) = access, let code else { return }
        step = .loading
        let pairings = pairings
        let asked = clock.now()
        call = Task { [weak self] in
            do {
                let pairing = try await pairings.inspect(code, for: signIn)
                guard !Task.isCancelled, let self else { return }
                if signIn.isCurrent {
                    show(pairing, askedAt: asked)
                } else {
                    step = .notSignedIn
                }
            } catch {
                guard !Task.isCancelled, let self else { return }
                step = Self.end(after: error) ?? .failed(Self.failure(of: error))
            }
        }
    }

    private func decide(_ decision: WebLoginDecision) {
        guard case .signedIn(let signIn) = access, let code, var asking = step.asking, asking.sending == nil else { return }
        guard signIn.isCurrent else {
            stopCountdown()
            step = .notSignedIn
            return
        }
        asking.sending = decision
        asking.failure = nil
        step = .asking(asking)
        let pairings = pairings
        call = Task { [weak self] in
            do {
                switch decision {
                case .approve: _ = try await pairings.approve(code, for: signIn)
                case .deny: try await pairings.deny(code, for: signIn)
                }
                guard !Task.isCancelled, let self else { return }
                stopCountdown()
                step = !signIn.isCurrent ? .notSignedIn : decision == .approve ? .approved : .denied
            } catch {
                guard !Task.isCancelled, let self else { return }
                decisionFailed(error)
            }
        }
    }

    private func decisionFailed(_ error: any Error) {
        if let end = Self.end(after: error) {
            stopCountdown()
            step = end
        } else if var current = step.asking {
            // The buttons come back, with why; the countdown may have run out meanwhile.
            current.sending = nil
            current.failure = Self.failure(of: error)
            step = .asking(current)
            expireIfDue()
        }
    }

    private func show(_ pairing: WebPairing, askedAt asked: ContinuousClock.Instant) {
        stopCountdown()
        countdown = WebLoginCountdown(pairing, askedAt: asked, clock: clock)
        step = .asking(WebLoginAsking(pairing: pairing, secondsLeft: countdown?.secondsLeft))
        guard !expireIfDue() else { return }
        countdown?.start { [weak self] left in
            guard let self, var asking = step.asking else { return }
            asking.secondsLeft = left
            step = .asking(asking)
            expireIfDue()
        }
    }

    /// At zero the pairing is over, which the page shows with no call. Not while a decision is out:
    /// the backend decides whether it came in time, and the page shows its answer.
    @discardableResult
    private func expireIfDue() -> Bool {
        guard let asking = step.asking, asking.sending == nil, asking.secondsLeft == 0 else { return false }
        stopCountdown()
        step = .ended(.expired)
        return true
    }

    private func stopCountdown() {
        countdown?.stop()
        countdown = nil
    }

    /// The step a refusal leads to: the pairing's end, or the session's; nil for one Try again may get past.
    private static func end(after error: any Error) -> WebLoginStep? {
        switch error as? WebPairingError {
        case .notSignedIn: .notSignedIn
        case .refused(_, "pairing_expired"?): .ended(.expired)
        case .refused(_, "pairing_used"?): .ended(.used)
        case .refused(_, "pairing_cancelled"?): .ended(.cancelled)
        case .refused(_, "pairing_denied"?): .ended(.denied)
        case .refused(_, "pairing_not_found"?): .ended(.notFound)
        default: nil
        }
    }

    private static func failure(of error: any Error) -> WebLoginFailure {
        switch error as? WebPairingError {
        case .refused(429, _): return .rateLimited
        case .unreachable: return .noNetwork
        case let known?:
            AppLogger.breadcrumb("a web sign-in call failed: \(known)", category: "webLogin")
        case nil:
            AppLogger.breadcrumb("a web sign-in call failed: \(type(of: error))", category: "webLogin")
        }
        return .other
    }
}
