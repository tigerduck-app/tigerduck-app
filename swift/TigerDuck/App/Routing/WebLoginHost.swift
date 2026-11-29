import SwiftUI
import UIKit

extension View {
    /// Shows the TigerDuck Web sign-in page the router's requests open, over whatever this window
    /// shows, once onboarding has ended.
    func webLoginHost() -> some View {
        modifier(WebLoginHost())
    }
}

private struct WebLoginHost: ViewModifier {
    private struct Wait: Equatable {
        let pending: Bool
        let onboarded: Bool
    }

    @Environment(AppEnvironment.self) private var app
    @State private var pages: WebLoginPages?
    @State private var hostWindow = HostWindow()
    @State private var presented = PresentedPage()

    func body(content: Content) -> some View {
        content
            .task(id: Wait(pending: app.router.webLogins.pending != nil, onboarded: app.hasCompletedOnboarding)) { take() }
            .task(id: pages?.shown.map(ObjectIdentifier.init)) { await follow() }
            .readsHostWindow(into: hostWindow)
    }

    private func take() {
        guard app.hasCompletedOnboarding, hostWindow.mayBeForeground, let request = app.router.webLogins.take() else { return }
        let pages = pages ?? WebLoginPages { [app] in Self.model(for: $0, in: app) }
        self.pages = pages
        pages.open(request)
    }

    /// Presents the page over the topmost presentation while one is shown, and closes it once none is.
    private func follow() async {
        guard let pages else { return }
        // Held until the next one is shown, so no later page can take its identity meanwhile.
        presented.model = pages.shown
        guard pages.shown != nil else {
            presented.controller?.dismiss(animated: true)
            presented.controller = nil
            return
        }
        if presented.controller?.presentingViewController != nil { return }
        guard let top = await hostWindow.presenter(), !Task.isCancelled, pages.shown != nil else { return }
        let page = UIHostingController(rootView: WebLoginPresentedPage(pages: pages, app: app))
        top.present(page, animated: true)
        presented.controller = page
    }

    private static func model(for request: WebLoginRequest, in app: AppEnvironment) -> WebLoginModel? {
        let access = WebLoginAccess(signIn: app.authService.session.currentSignIn, signedIn: app.authService.hasStoredCredentials)
        let pairings = WebPairingClient(tokens: app.authTokenManager)
        switch request {
        case .link(let link): return WebLoginModel(pairings: pairings, access: access, link: link)
        case .scan: return WebLoginModel(pairings: pairings, access: access, link: nil)
        #if DEBUG
        case .preview(let sample): return WebLoginPreview.model(for: sample)
        #endif
        }
    }
}

private final class PresentedPage {
    weak var controller: UIViewController?
    var model: WebLoginModel?
}

/// A view UIKit presents does not inherit the root's environment.
private struct WebLoginPresentedPage: View {
    let pages: WebLoginPages
    let app: AppEnvironment

    var body: some View {
        Group {
            if let model = pages.shown {
                WebLoginPage(model: model, onClose: pages.end).id(ObjectIdentifier(model))
            }
        }
        .tint(app.preferences.accentTint)
        .appAppearance()
        .environment(app)
        // Swiped away, the page is closed as its Close button closes it.
        .onDisappear { pages.end() }
    }
}
