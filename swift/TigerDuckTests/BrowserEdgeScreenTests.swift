#if os(iOS)
import Defaults
import SwiftUI
import Testing
import UIKit
import WebKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct BrowserEdgeScreenTests {
    private struct Presenter: View {
        @State private var shown = true

        var body: some View {
            Color.clear.fullScreenCover(isPresented: $shown) {
                TigerDuckBrowserView(url: URL(string: "https://edge-test.ntust.edu.tw/")!)
            }
        }
    }

    private static func show(in style: UIUserInterfaceStyle) async throws -> (UIWindow, WKWebView) {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 375, height: 812)
        window.overrideUserInterfaceStyle = style
        window.rootViewController = UIHostingController(rootView: Presenter())
        window.makeKeyAndVisible()
        try await waitUntil { !window.descendants(ofType: WKWebView.self).isEmpty }
        let webView = try #require(window.descendants(ofType: WKWebView.self).first)
        try await waitUntil { webView.window != nil && webView.bounds.height > 0 }
        return (window, webView)
    }

    /// The appearance, the app's style around the browser, and the style the browser takes.
    nonisolated static let schemes: [(BrowserAppearance, UIUserInterfaceStyle, UIUserInterfaceStyle)] = [
        (.automatic, .dark, .dark), (.light, .dark, .light), (.dark, .light, .dark),
    ]

    @Test("with the address bar at the bottom, the page runs under the status bar, in the scheme it is drawn in",
          arguments: schemes)
    func thePageReachesTheTop(appearance: BrowserAppearance, app: UIUserInterfaceStyle, expected: UIUserInterfaceStyle) async throws {
        Defaults[.browserAddressBar] = .bottom
        Defaults[.browserAppearance] = appearance
        defer { Defaults.reset(.browserAddressBar, .browserAppearance) }
        let (window, webView) = try await Self.show(in: app)
        defer {
            window.rootViewController?.dismiss(animated: false)
            window.isHidden = true
        }

        #expect(webView.convert(webView.bounds, to: window).minY == 0)
        // The status bar takes the presented controller's style.
        let cover = try #require(window.rootViewController?.presentedViewController)
        try await waitUntil { cover.traitCollection.userInterfaceStyle == expected }
        #expect(webView.traitCollection.userInterfaceStyle == expected)
    }
}
#endif
