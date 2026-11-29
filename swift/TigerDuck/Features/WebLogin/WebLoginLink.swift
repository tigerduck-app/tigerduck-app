import Foundation

/// A TigerDuck Web sign-in link, `<site>/WEBLOGIN#<code>`, as read: the site is the one whose page
/// shows the QR code, `https://web.tigerduck.app` or a local web's, and any site's reads the same.
nonisolated enum WebLoginLink: Hashable, Sendable {
    case code(WebLoginCode)
    /// A sign-in link with no code, or with one no pairing has: nothing is sent for it.
    case invalid

    private static let path = "weblogin"

    /// The backend's codes are 43 base64url characters and it takes up to 128, so a longer one, or
    /// one with any other character, could only be unknown to it.
    private static let codeCharacters = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")

    /// `text` as scanned, typed or opened, when it is a sign-in link: a link on any site, with
    /// `https://`, `http://` or no scheme (no other), whose last path segment is `WEBLOGIN` with an optional `/`,
    /// in any letter case, and the code in the fragment as written. As a class table's share code
    /// is read off the share host, only what follows the host counts: the app never loads the link,
    /// so its host could take a code nowhere, and every build reads every site's codes, a local
    /// web's included. A query a chat app adds is dropped. Nil for anything else, a word with no
    /// site included, so a stray QR code or word never shows an error.
    init?(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = trimmed.prefix { $0 != "#" && $0 != "?" }.lowercased()
        let scheme = ["https://", "http://"].first { lowered.hasPrefix($0) }
        var address = lowered.dropFirst(scheme?.count ?? 0)
        if address.hasSuffix("/") { address = address.dropLast() }
        let suffix = "/" + Self.path
        guard address.hasSuffix(suffix) else { return nil }
        // A web page's link names a site before its path, so another scheme's link or a bare path is
        // none: a host name, an IPv4 address or a bracketed IPv6 one, and any port.
        let site = address.dropLast(suffix.count).prefix { $0 != "/" }
        guard site.wholeMatch(of: #/([a-z0-9-]+(\.[a-z0-9-]+)*\.?|\[[0-9a-f.]*:[0-9a-f:.]*\])(:[0-9]{1,5})?/#) != nil else { return nil }
        let code = trimmed.firstIndex(of: "#").map { trimmed[trimmed.index(after: $0)...] } ?? ""
        let isCode = (1...128).contains(code.count) && code.allSatisfy(Self.codeCharacters.contains)
        self = isCode ? .code(WebLoginCode(value: String(code))) : .invalid
    }

    /// The link the system opened the app with: a Universal Link, which is https, or the share
    /// page's `tigerduck://share/WEBLOGIN#<code>`, which stands for the share host's.
    init?(_ url: URL) {
        if url.scheme == ClassTableShareLink.scheme, url.host() == ClassTableShareLink.host {
            let fragment = url.fragment(percentEncoded: true).map { "#" + $0 } ?? ""
            self.init(ClassTableShareCode.shareHost + url.path(percentEncoded: true) + fragment)
        } else if url.scheme?.lowercased() == "https" {
            self.init(url.absoluteString)
        } else {
            return nil
        }
    }

    /// Whether `text` is a link of any type on the share host, as a class table's share code is.
    static func isShareLink(_ text: String) -> Bool {
        let address = text.trimmingCharacters(in: .whitespacesAndNewlines).prefix { $0 != "#" && $0 != "?" }
        return host(of: address) == shareHost
    }

    private static let shareHost = TLSPinMatcher.hostName(ClassTableShareCode.shareHostName)

    /// The host of `address`, normalized and without its port, with or without its `https://` or
    /// `http://`.
    private static func host(of address: Substring) -> String? {
        let lowered = address.lowercased()
        let scheme = ["https://", "http://"].first { lowered.hasPrefix($0) }
        let authority = lowered.dropFirst(scheme?.count ?? 0).prefix { $0 != "/" }
        // A port is the digits after the last colon; anything else there (`:443@other`) is no port.
        var host = authority
        if let colon = authority.lastIndex(of: ":") {
            let port = authority[authority.index(after: colon)...]
            if !port.isEmpty, port.allSatisfy(\.isASCII), port.allSatisfy(\.isNumber) { host = authority[..<colon] }
        }
        return host.isEmpty ? nil : TLSPinMatcher.hostName(String(host))
    }
}
