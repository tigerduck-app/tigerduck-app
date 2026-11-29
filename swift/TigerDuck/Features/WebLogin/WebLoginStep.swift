import Foundation

/// Whom the page may approve for, read once as it opens.
enum WebLoginAccess: Equatable {
    /// Every call goes under the sign-in, and none once it has ended.
    case signedIn(SignIn)
    case notSignedIn
    case demo

    /// No one while the school account is signed out, as TigerSync's session is that account's, and
    /// never the demo, which counts as signed in.
    init(signIn: SignIn, signedIn: Bool) {
        if signIn.isDemo {
            self = .demo
        } else if signedIn, signIn.isCurrent {
            self = .signedIn(signIn)
        } else {
            self = .notSignedIn
        }
    }
}

/// The pairing's own end, which no call can change: each the backend's code, or the link's.
enum WebLoginEnd: Equatable {
    case expired, used, cancelled, denied, notFound, invalidCode

    var messageKey: LocalizedStringResource {
        switch self {
        case .expired: "web_login_expired"
        case .used: "web_login_used"
        case .cancelled: "web_login_cancelled"
        case .denied: "web_login_already_denied"
        case .notFound: "web_login_not_found"
        case .invalidCode: "web_login_invalid_code"
        }
    }
}

/// A call that got no answer the page can act on; Try again sends it again.
enum WebLoginFailure: Equatable {
    case rateLimited, noNetwork, other

    var messageKey: LocalizedStringResource {
        switch self {
        case .rateLimited: "web_login_rate_limited"
        case .noNetwork: "web_login_no_network"
        case .other: "web_login_failed"
        }
    }
}

enum WebLoginDecision: Equatable {
    case approve, deny
}

/// Over the scanner: a code it read that it cannot take.
enum WebLoginScannerNotice: Equatable {
    case notWebLogin, invalidCode

    var messageKey: LocalizedStringResource {
        switch self {
        case .notWebLogin: "web_login_not_web_login_code"
        case .invalidCode: "web_login_invalid_code"
        }
    }
}

/// The pairing, for the student to approve or deny. `secondsLeft` counts down to its end, nil when
/// the backend gave none; `sending` is the decision out, and `failure` why the last one got no
/// answer, with both buttons back.
struct WebLoginAsking: Equatable {
    var pairing: WebPairing
    var secondsLeft: Int?
    var sending: WebLoginDecision?
    var failure: WebLoginFailure?
}

/// Where the page is. One call at a time: none starts while `loading` or a decision is out.
enum WebLoginStep: Equatable {
    case scanning
    /// The pairing is being inspected.
    case loading
    case asking(WebLoginAsking)
    case approved
    case denied
    case ended(WebLoginEnd)
    /// The inspection got no answer; Try again asks again.
    case failed(WebLoginFailure)
    case notSignedIn
    case demo

    var asking: WebLoginAsking? {
        if case .asking(let asking) = self { asking } else { nil }
    }
}
