import Foundation
import Testing
@testable import TigerDuck

/// `suffix` on this build's TigerDuck Web site, as its QR codes write it: `siteLink("/WEBLOGIN#…")`.
nonisolated func siteLink(_ suffix: String) -> String {
    WebLoginLink.site.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + suffix
}

/// A TigerDuck Web sign-in link, `<site>/WEBLOGIN#<code>`, as scanned, typed or opened: the site is
/// the one whose page showed the QR code, `https://web.tigerduck.app` for a Release build.
@MainActor
struct WebLoginLinkTests {
    // 43 base64url characters, as the backend's codes are, in both letter cases.
    private nonisolated static let code = "aB3_-xYz09QwErTyUiOpAsDfGhJkLzXcVbNm1234567"

    private static let site = URL(string: "https://web.tigerduck.app")!

    private func read(_ text: String, site: URL = Self.site) -> WebLoginLink? {
        WebLoginLink(text, site: site)
    }

    private func code(of text: String, site: URL = Self.site) -> String? {
        if case .code(let code) = read(text, site: site) { code.value } else { nil }
    }

    private func link(_ text: String) throws -> WebLoginLink? {
        WebLoginLink(try #require(URL(string: text), "\(text)"), site: Self.site)
    }

    @Test("a sign-in link gives its code as written, with the whitespace a scanner hands over around it")
    func givesCode() {
        #expect(code(of: "https://web.tigerduck.app/WEBLOGIN#\(Self.code)") == Self.code)
        #expect(code(of: "  https://web.tigerduck.app/WEBLOGIN#\(Self.code)\n") == Self.code)
    }

    @Test("the host and the path read in any letter case, and the code keeps its own")
    func letterCase() {
        for text in [
            "HTTPS://WEB.TIGERDUCK.APP/WEBLOGIN#\(Self.code)",
            "https://Web.TigerDuck.app/WebLogin#\(Self.code)",
            "https://web.tigerduck.app/weblogin/#\(Self.code)",
            "web.tigerduck.app/weblogin#\(Self.code)",
            "http://web.tigerduck.app./WEBLOGIN#\(Self.code)",
        ] {
            #expect(code(of: text) == Self.code, "\(text)")
        }
    }

    @Test("a query a chat app tags on is dropped")
    func query() {
        #expect(code(of: "https://web.tigerduck.app/WEBLOGIN?fbclid=abc#\(Self.code)") == Self.code)
    }

    @Test("no fragment, an empty one or one no pairing has is an invalid code", arguments: [
        "https://web.tigerduck.app/WEBLOGIN",
        "https://web.tigerduck.app/WEBLOGIN#",
        "https://web.tigerduck.app/WEBLOGIN#not a code",
        "https://web.tigerduck.app/WEBLOGIN#" + String(repeating: "a", count: 129),
        "https://web.tigerduck.app/WEBLOGIN#c%C3%B3digo",
    ])
    func invalid(text: String) {
        #expect(read(text) == .invalid)
    }

    @Test("a share link, another path, another host or other text is not a sign-in link", arguments: [
        "HTTPS://SHARE.TIGERDUCK.APP/CLASSTABLE/1ABCDEF",
        // The share host carries no sign-in: the web's QR code names the web's own site.
        "https://share.tigerduck.app/WEBLOGIN#\(code)",
        "https://web.tigerduck.app/WEBLOGINX#\(code)",
        "https://web.tigerduck.app/WEBLOGIN/more#\(code)",
        "https://web.tigerduck.app.example.com/WEBLOGIN#\(code)",
        "https://web.tigerduck.app@example.com/WEBLOGIN#\(code)",
        "https://example.com/WEBLOGIN#\(code)",
        "hello",
        "",
    ])
    func notSignInLinks(text: String) {
        #expect(read(text) == nil)
    }

    @Test("a local site reads the links on its own host and port alone")
    func localSite() throws {
        let local = try #require(URL(string: "http://localhost:5173"))
        #expect(code(of: "http://localhost:5173/WEBLOGIN#\(Self.code)", site: local) == Self.code)
        #expect(code(of: "http://localhost:5173/WEBLOGIN#\(Self.code)", site: try #require(URL(string: "http://localhost:5173/"))) == Self.code)
        #expect(read("http://localhost:5174/WEBLOGIN#\(Self.code)", site: local) == nil)
        #expect(read("http://localhost/WEBLOGIN#\(Self.code)", site: local) == nil)
        // A build set to a local site takes no production code to its local backend.
        #expect(read("https://web.tigerduck.app/WEBLOGIN#\(Self.code)", site: local) == nil)
    }

    @Test("a port the scheme gives by default is the same as none, on the link and on the site")
    func defaultPorts() throws {
        #expect(code(of: "https://web.tigerduck.app:443/WEBLOGIN#\(Self.code)") == Self.code)
        #expect(code(of: "http://web.tigerduck.app:80/WEBLOGIN#\(Self.code)") == Self.code)
        #expect(read("https://web.tigerduck.app:8443/WEBLOGIN#\(Self.code)") == nil)
        // With no scheme, the port is read against the site's.
        #expect(code(of: "web.tigerduck.app:443/WEBLOGIN#\(Self.code)") == Self.code)
        #expect(code(of: "localhost:5173/WEBLOGIN#\(Self.code)", site: try #require(URL(string: "http://localhost:5173"))) == Self.code)
        let explicit = try #require(URL(string: "https://web.tigerduck.app:443"))
        #expect(code(of: "https://web.tigerduck.app/WEBLOGIN#\(Self.code)", site: explicit) == Self.code)
        #expect(try WebLoginLink(#require(URL(string: "https://web.tigerduck.app/WEBLOGIN#\(Self.code)")), site: explicit)
            == .code(WebLoginCode(value: Self.code)))
    }

    @Test("an IPv6 site reads its links, scanned or opened")
    func ipv6Site() throws {
        let local = try #require(URL(string: "http://[::1]:5173"))
        #expect(code(of: "http://[::1]:5173/WEBLOGIN#\(Self.code)", site: local) == Self.code)
        #expect(read("http://[::1]:5174/WEBLOGIN#\(Self.code)", site: local) == nil)
        let opened = try #require(URL(string: "https://[::1]:5173/WEBLOGIN#\(Self.code)"))
        #expect(WebLoginLink(opened, site: local) == .code(WebLoginCode(value: Self.code)))
    }

    @Test("a host's trailing dot is dropped before its port, and a port must be a number")
    func trailingDotWithPort() throws {
        let local = try #require(URL(string: "http://localhost:5173"))
        #expect(code(of: "http://localhost.:5173/WEBLOGIN#\(Self.code)", site: local) == Self.code)
        #expect(read("http://localhost:51x3/WEBLOGIN#\(Self.code)", site: local) == nil)
    }

    @Test("the build's own site is the one read, web.tigerduck.app unless a Debug build sets another")
    func buildSite() {
        #expect(AppURLs.productionWeb == URL(string: "https://web.tigerduck.app"))
        #expect(WebLoginLink.site == AppURLs.web)
        if case .code(let code) = WebLoginLink(siteLink("/WEBLOGIN#\(Self.code)")) {
            #expect(code.value == Self.code)
        } else {
            Issue.record("\(WebLoginLink.site)'s link was not read")
        }
    }

    @Test("a share link of any type is one, and other text is not")
    func shareLinks() {
        #expect(WebLoginLink.isShareLink("HTTPS://SHARE.TIGERDUCK.APP/CLASSTABLE/1ABCDEF"))
        #expect(WebLoginLink.isShareLink("share.tigerduck.app/OTHER/x"))
        #expect(!WebLoginLink.isShareLink("https://share.tigerduck.app.example.com/CLASSTABLE/1"))
        #expect(!WebLoginLink.isShareLink("https://example.com"))
        #expect(!WebLoginLink.isShareLink("1KNTO5SJB234O09283J89PYINHMLGU86XQH3K2WVREW0CHIZS78"))
    }

    @Test("a Universal Link on the site opens with its code; a share host or custom scheme one does not")
    func openedLinks() throws {
        for text in [
            "https://web.tigerduck.app/WEBLOGIN#\(Self.code)",
            "https://web.tigerduck.app/weblogin#\(Self.code)",
            "https://web.tigerduck.app/WebLogin/?utm=x#\(Self.code)",
            "https://web.tigerduck.app:443/WEBLOGIN#\(Self.code)",
        ] {
            #expect(try link(text) == .code(WebLoginCode(value: Self.code)), "\(text)")
        }
        #expect(try link("https://web.tigerduck.app/WEBLOGIN") == .invalid)
        for text in ["https://web.tigerduck.app/classes", "https://share.tigerduck.app/WEBLOGIN#\(Self.code)",
                     "tigerduck://share/WEBLOGIN#\(Self.code)", "tigerduck://assignment/12",
                     "http://web.tigerduck.app/WEBLOGIN#\(Self.code)"] {
            #expect(try link(text) == nil, "\(text)")
        }
    }

    /// This build's site as a Universal Link, which is always https, or nil for a site that could take
    /// none (a Debug site on http's port 443).
    private nonisolated static var universalLink: URL? {
        let site = WebLoginLink.site
        guard let host = site.host() else { return nil }
        let bare = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        let name = bare.contains(":") ? "[\(bare)]" : bare
        // The site's port, unless it is the one its own scheme gives by default.
        let defaultPort = site.scheme?.lowercased() == "http" ? 80 : 443
        let port = site.port.flatMap { $0 == defaultPort ? nil : ":\($0)" } ?? ""
        guard let url = URL(string: "https://\(name)\(port)/WEBLOGIN#\(code)"), WebLoginLink(url) != nil else { return nil }
        return url
    }

    @Test("the router opens the sign-in page for a sign-in link, and leaves a share link to the import",
          .enabled(if: universalLink != nil, "a Debug site on http's port 443 takes no Universal Link"))
    func routing() throws {
        let router = AppRouter()
        router.open(try #require(Self.universalLink), signIn: testSignIn)
        #expect(router.webLogins.take() == .link(.code(WebLoginCode(value: Self.code))))
        #expect(router.pendingWidgetDestination == nil)

        router.open(try #require(URL(string: "tigerduck://share/WEBLOGIN#\(Self.code)")), signIn: testSignIn)
        #expect(router.webLogins.take() == nil)
    }

    @Test("the code is left out of every printed form")
    func redacted() throws {
        let link = try #require(read("https://web.tigerduck.app/WEBLOGIN#\(Self.code)"))
        let request = WebLoginRequest.link(link)
        for printed in [
            "\(link)", String(reflecting: link), "\(request)", String(reflecting: request),
            String(describing: WebLoginCode(value: Self.code)), Self.dumped(link),
        ] {
            #expect(!printed.contains(Self.code), "\(printed)")
        }
    }

    private static func dumped(_ value: Any) -> String {
        var text = ""
        dump(value, to: &text)
        return text
    }
}
