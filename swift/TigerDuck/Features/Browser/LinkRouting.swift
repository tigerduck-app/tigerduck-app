import Defaults
import SwiftUI
import UIKit

/// One place decides where every link the app opens goes, so no screen opens a school page
/// outside the TigerDuck browser.
nonisolated enum LinkRouting {
    enum Destination: Equatable {
        case browser(URL)
        case system(URL)
    }

    /// The browser hands any page it would not load to the system, so only those it loads open
    /// in it.
    static func destination(for url: URL, moodleAppInstalled: Bool, moodleOpenTarget: MoodleOpenTarget) -> Destination {
        if url.scheme?.lowercased() == "moodlemobile" {
            if moodleAppInstalled && moodleOpenTarget == .app { return .system(url) }
            return .browser(moodlePage(in: url) ?? AppConstants.moodleBaseURL)
        }
        return BrowserRouting.decision(for: url) == .load ? .browser(url) : .system(url)
    }

    /// Only a site-relative path is taken, so a crafted link cannot send the browser off Moodle.
    static func moodlePage(in link: URL) -> URL? {
        let text = link.absoluteString
        guard let start = text.range(of: "?redirect=")?.upperBound,
              let path = text[start...].removingPercentEncoding,
              path.hasPrefix("/"), !path.hasPrefix("//") else { return nil }
        return URL(string: path, relativeTo: AppConstants.moodleBaseURL)?.absoluteURL
    }

    @MainActor static var opensMoodleApp: Bool {
        opensMoodleApp(isInstalled: isMoodleAppInstalled, for: AccountSession.school.currentSignIn)
    }

    static func opensMoodleApp(isInstalled: Bool, for signIn: SignIn) -> Bool {
        isInstalled && !signIn.isDemo
    }

    // canOpenURL answers for moodlemobile because Info.plist lists it in LSApplicationQueriesSchemes.
    @MainActor private static var isMoodleAppInstalled: Bool {
        UIApplication.shared.canOpenURL(URL.knownGood("moodlemobile://"))
    }
}

/// Opens a Moodle link in a target picked for that link alone rather than the one in Settings.
struct MoodleOpenAction {
    fileprivate let open: (URL, MoodleOpenTarget) -> Void

    func callAsFunction(_ url: URL, in target: MoodleOpenTarget) { open(url, target) }
}

extension EnvironmentValues {
    @Entry var openMoodleLinkIn: MoodleOpenAction?
}

extension View {
    /// Opens every link the content opens where `LinkRouting` says, showing the TigerDuck
    /// browser over this view. SwiftUI presents nothing over another presentation, so a sheet
    /// that opens links gets its own.
    func linkRouting() -> some View {
        modifier(LinkRoutingHost())
    }
}

private struct LinkRoutingHost: ViewModifier {
    @Environment(\.openURL) private var openOutside
    /// The host this one's presentation sits in, which hands a link on with the same target.
    @Environment(\.openMoodleLinkIn) private var openOutsideIn
    @State private var page: BrowserLink?

    func body(content: Content) -> some View {
        content
            .environment(\.openURL, OpenURLAction { route($0, in: Defaults[.moodleOpenTarget]) })
            .environment(\.openMoodleLinkIn, MoodleOpenAction { _ = route($0, in: $1) })
            .fullScreenCover(item: $page) { TigerDuckBrowserView(url: $0.url) }
    }

    private func route(_ url: URL, in target: MoodleOpenTarget) -> OpenURLAction.Result {
        let installed = url.scheme?.lowercased() == "moodlemobile" && LinkRouting.opensMoodleApp
        switch LinkRouting.destination(for: url, moodleAppInstalled: installed, moodleOpenTarget: target) {
        case .browser(let url): page = BrowserLink(url: url)
        case .system(let url):
            if let openOutsideIn { openOutsideIn(url, in: target) } else { openOutside(url) }
        }
        return .handled
    }
}

private struct BrowserLink: Identifiable {
    let url: URL
    var id: URL { url }
}
