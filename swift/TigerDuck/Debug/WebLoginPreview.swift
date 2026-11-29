#if DEBUG && os(iOS)
import SwiftUI

/// The made-up pairings Settings › Developer opens the sign-in page with.
enum WebLoginSample: String, CaseIterable {
    case taiwan, eastAsia, abroad, noPlace, expiring

    var title: String {
        switch self {
        case .taiwan: "Web sign-in: from Taiwan"
        case .eastAsia: "Web sign-in: from Hong Kong"
        case .abroad: "Web sign-in: from abroad"
        case .noPlace: "Web sign-in: no location"
        case .expiring: "Web sign-in: expiring in 15 s"
        }
    }
}

/// Made-up answers, so the page's states can be seen without a TigerSync account: it sends nothing,
/// and approving or denying always lands after a moment. The addresses are documentation's
/// (RFC 5737 and RFC 3849).
struct WebLoginPreview: WebPairings {
    static let link = WebLoginLink(AppURLs.productionWeb.absoluteString + "/WEBLOGIN#preview", site: AppURLs.productionWeb)
    let sample: WebLoginSample
    var delay: Duration = .milliseconds(800)

    /// A page over `sample`, under the school account's sign-in, which the made-up client never sends.
    static func model(for sample: WebLoginSample) -> WebLoginModel {
        WebLoginModel(pairings: WebLoginPreview(sample: sample), access: .signedIn(AccountSession.school.currentSignIn), link: link)
    }

    func inspect(_ code: WebLoginCode, for signIn: SignIn) async throws -> WebPairing {
        try await AppClock.sleep(until: .now + delay)
        let client = switch sample {
        case .taiwan, .expiring:
            WebClient(browser: "Chrome", os: "macOS", city: "Taipei", region: "Taipei City", country: "TW",
                      latitude: 25.0, longitude: 121.5, network: "203.0.113.0/24")
        case .eastAsia:
            WebClient(browser: "Edge", os: "Windows", city: "Hong Kong", country: "HK",
                      latitude: 22.3, longitude: 114.2, network: "192.0.2.0/24")
        case .abroad:
            WebClient(browser: "Safari", os: "iOS", city: "Frankfurt am Main", region: "Hesse", country: "DE",
                      latitude: 50.1, longitude: 8.7, network: "2001:db8:1234::/48")
        case .noPlace:
            WebClient(browser: "Firefox", os: "Windows", network: "198.51.100.0/24")
        }
        let seconds = sample == .expiring ? 15 : 120
        let now = Date()
        return WebPairing(
            confirmationNumber: "4821", client: client, createdAt: now.addingTimeInterval(-3),
            expiresAt: now.addingTimeInterval(TimeInterval(seconds)), expiresIn: seconds
        )
    }

    func approve(_ code: WebLoginCode, for signIn: SignIn) async throws -> WebPairing {
        try await inspect(code, for: signIn)
    }

    func deny(_ code: WebLoginCode, for signIn: SignIn) async throws {
        try await AppClock.sleep(until: .now + delay)
    }
}

/// Each preview as a row, which opens the page as a link would.
struct WebLoginPreviewRows: View {
    @Environment(AppEnvironment.self) private var app: AppEnvironment?

    var body: some View {
        ForEach(WebLoginSample.allCases, id: \.self) { sample in
            Button(sample.title) { app?.router.webLogins.preview(sample) }
        }
    }
}

/// The page alone over a made-up answer, as `-webLoginFixture <state>` opens it in place of the app,
/// for screenshots of each state on a simulator with no account.
struct WebLoginFixtureApp: App {
    static let argument = "-webLoginFixture"

    var body: some Scene {
        WindowGroup { WebLoginFixture(state: Self.state) }
    }

    private static var state: String {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: argument).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil } ?? ""
    }
}

private struct WebLoginFixture: View {
    let state: String
    @State private var model: WebLoginModel?

    var body: some View {
        Color.backgroundPrimary.ignoresSafeArea()
            .sheet(item: $model) { WebLoginPage(model: $0, onClose: {}).interactiveDismissDisabled() }
            .task {
                let model = Self.model(for: state)
                self.model = model
                guard state == "approved" else { return }
                while model.step.asking == nil { try? await AppClock.sleep(until: .now + .milliseconds(50)) }
                model.approve()
            }
    }

    private static func model(for state: String) -> WebLoginModel {
        let signedIn = WebLoginAccess.signedIn(AccountSession.school.currentSignIn)
        let sample = WebLoginSample(rawValue: state) ?? .taiwan
        switch state {
        case "loading": return WebLoginModel(pairings: WebLoginPreview(sample: .taiwan, delay: .seconds(3600)), access: signedIn, link: WebLoginPreview.link)
        case "failed": return WebLoginModel(pairings: FailingPairings(), access: signedIn, link: WebLoginPreview.link)
        case "notSignedIn": return WebLoginModel(pairings: FailingPairings(), access: .notSignedIn, link: WebLoginPreview.link)
        case "demo": return WebLoginModel(pairings: FailingPairings(), access: .demo, link: WebLoginPreview.link)
        default: return WebLoginModel(pairings: WebLoginPreview(sample: sample, delay: .zero), access: signedIn, link: WebLoginPreview.link)
        }
    }
}

private struct FailingPairings: WebPairings {
    func inspect(_ code: WebLoginCode, for signIn: SignIn) async throws -> WebPairing { throw WebPairingError.unreachable }
    func approve(_ code: WebLoginCode, for signIn: SignIn) async throws -> WebPairing { throw WebPairingError.unreachable }
    func deny(_ code: WebLoginCode, for signIn: SignIn) async throws { throw WebPairingError.unreachable }
}
#endif
