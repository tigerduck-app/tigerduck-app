import Foundation

enum AppURLs {
    static let website        = URL(string: "https://tigerduck.app")!
    static let github         = URL(string: "https://github.com/tigerduck-app")!
    static let privacyPolicy    = URL(string: "https://tigerduck.app/privacy-policy")!
    static let deleteAccount    = URL(string: "https://tigerduck.app/delete-account")!
    static let learnMoreTigerSync = URL(string: "https://tigerduck.app/tigersync")!
    static let issues         = URL(string: "https://github.com/tigerduck-app/tigerduck-app/issues")!
    /// TigerDuck Web's site, which Release builds read sign-in QR codes from and whose Universal
    /// Links (`/WEBLOGIN`) open the app.
    static let productionWeb  = URL(string: "https://web.tigerduck.app")!
    /// The TigerDuck Web site whose sign-in QR codes this build reads (`WebLoginLink`):
    /// `productionWeb`, or in a Debug build Secrets.plist's `DebugWebURL`, the web whose pairings
    /// `DebugServerURL`'s backend holds (the local web dev server, such as `http://localhost:5173`).
    /// Read once. The app never loads it: it decides which codes are read, never where one is sent.
    static let web: URL = {
        #if DEBUG
        if let raw = PushServerConfig.secretsPlistDict()?["DebugWebURL"] as? String,
           let url = URL(string: raw), PushServerConfig.isOverrideAllowed(url) {
            return url
        }
        #endif
        return productionWeb
    }()
    /// Public uptime page for every TigerDuck-facing service. It 302s to
    /// `status.ntust.org`, which the system browser follows in place.
    static let serverStatus   = URL(string: "https://status.tigerduck.app/")!
}
