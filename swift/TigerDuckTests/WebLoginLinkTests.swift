import Foundation
import Testing
@testable import TigerDuck

/// A TigerDuck Web sign-in link, `<site>/WEBLOGIN#<code>`, as scanned, typed or opened: as a class
/// table's share code is read off the share host, only what follows the host counts, the last path
/// segment and the fragment. The app never loads the link, so its host could take a code nowhere.
@MainActor
struct WebLoginLinkTests {
    // 43 base64url characters, as the backend's codes are, in both letter cases.
    private nonisolated static let code = "aB3_-xYz09QwErTyUiOpAsDfGhJkLzXcVbNm1234567"

    private func code(of text: String) -> String? {
        if case .code(let code) = WebLoginLink(text) { code.value } else { nil }
    }

    private func link(_ text: String) throws -> WebLoginLink? {
        WebLoginLink(try #require(URL(string: text), "\(text)"))
    }

    @Test("a sign-in link gives its code as written, with the whitespace a scanner hands over around it")
    func givesCode() {
        #expect(code(of: "https://web.tigerduck.app/WEBLOGIN#\(Self.code)") == Self.code)
        #expect(code(of: "  https://web.tigerduck.app/WEBLOGIN#\(Self.code)\n") == Self.code)
    }

    @Test("the path reads in any letter case, with or without a scheme or a last slash, and the code keeps its own")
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
        #expect(WebLoginLink(text) == .invalid)
    }

    @Test("a sign-in link on any site reads the same, the local web's and the share host's included", arguments: [
        "http://localhost:5173/WEBLOGIN#\(code)",
        "http://192.168.10.160:5173/WEBLOGIN#\(code)",
        "https://share.tigerduck.app/WEBLOGIN#\(code)",
        "https://example.com/a/WEBLOGIN#\(code)",
        "localhost:5173/weblogin/#\(code)",
        "http://[::1]:5173/WEBLOGIN#\(code)",
    ])
    func anySite(text: String) {
        #expect(code(of: text) == Self.code)
    }

    @Test("another last segment, a share code or a word with no site is not a sign-in link", arguments: [
        "HTTPS://SHARE.TIGERDUCK.APP/CLASSTABLE/1ABCDEF",
        "https://web.tigerduck.app/WEBLOGINX#\(code)",
        "https://web.tigerduck.app/WEBLOGIN/more#\(code)",
        "https://web.tigerduck.app/#\(code)",
        "https://web.tigerduck.app#\(code)",
        "tigerduck://share/WEBLOGIN#\(code)",
        "ftp://example.com/WEBLOGIN#\(code)",
        "/notes/WEBLOGIN#\(code)",
        "./notes/WEBLOGIN#\(code)",
        "data:text/plain,notes/WEBLOGIN#\(code)",
        "[abc]/WEBLOGIN#\(code)",
        "https://web.tigerduck.app@example.com/WEBLOGIN#\(code)",
        "WEBLOGIN#\(code)",
        "weblogin",
        "hello",
        "",
    ])
    func notSignInLinks(text: String) {
        #expect(WebLoginLink(text) == nil)
    }

    @Test("a share link of any type is one, and other text is not")
    func shareLinks() {
        #expect(WebLoginLink.isShareLink("HTTPS://SHARE.TIGERDUCK.APP/CLASSTABLE/1ABCDEF"))
        #expect(WebLoginLink.isShareLink("share.tigerduck.app/OTHER/x"))
        #expect(WebLoginLink.isShareLink("https://share.tigerduck.app:443/CLASSTABLE/1ABCDEF"))
        #expect(!WebLoginLink.isShareLink("https://share.tigerduck.app.example.com/CLASSTABLE/1"))
        #expect(!WebLoginLink.isShareLink("https://share.tigerduck.app:443@other.example/x"))
        #expect(!WebLoginLink.isShareLink("https://example.com"))
        #expect(!WebLoginLink.isShareLink("1KNTO5SJB234O09283J89PYINHMLGU86XQH3K2WVREW0CHIZS78"))
    }

    @Test("a Universal Link or the share page's tigerduck://share link opens with its code")
    func openedLinks() throws {
        for text in [
            "https://web.tigerduck.app/WEBLOGIN#\(Self.code)",
            "https://web.tigerduck.app/weblogin#\(Self.code)",
            "https://web.tigerduck.app/WebLogin/?utm=x#\(Self.code)",
            "https://web.tigerduck.app:443/WEBLOGIN#\(Self.code)",
            "https://share.tigerduck.app/WEBLOGIN#\(Self.code)",
            "tigerduck://share/WEBLOGIN#\(Self.code)",
        ] {
            #expect(try link(text) == .code(WebLoginCode(value: Self.code)), "\(text)")
        }
        #expect(try link("https://web.tigerduck.app/WEBLOGIN") == .invalid)
        #expect(try link("tigerduck://share/WEBLOGIN#") == .invalid)
        for text in ["https://web.tigerduck.app/classes", "https://share.tigerduck.app/CLASSTABLE/1ABC",
                     "tigerduck://assignment/12", "tigerduck://Share/WEBLOGIN#x",
                     "http://web.tigerduck.app/WEBLOGIN#\(Self.code)"] {
            #expect(try link(text) == nil, "\(text)")
        }
    }

    @Test("the router opens the sign-in page for a sign-in link, from a Universal Link or the custom scheme")
    func routing() throws {
        let router = AppRouter()
        router.open(try #require(URL(string: "https://web.tigerduck.app/WEBLOGIN#\(Self.code)")), signIn: testSignIn)
        #expect(router.webLogins.take() == .link(.code(WebLoginCode(value: Self.code))))
        #expect(router.pendingWidgetDestination == nil)

        router.open(try #require(URL(string: "tigerduck://share/WEBLOGIN")), signIn: testSignIn)
        #expect(router.webLogins.take() == .link(.invalid))
        #expect(router.webLogins.take() == nil)
    }

    @Test("the code is left out of every printed form")
    func redacted() throws {
        let link = try #require(WebLoginLink("https://web.tigerduck.app/WEBLOGIN#\(Self.code)"))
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
