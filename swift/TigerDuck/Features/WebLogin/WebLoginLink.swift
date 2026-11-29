import Foundation

/// A TigerDuck Web sign-in link, `https://share.tigerduck.app/WEBLOGIN#<code>`, as read.
nonisolated enum WebLoginLink: Hashable, Sendable {
    case code(WebLoginCode)
    /// A sign-in link with no code, or with one no pairing has: nothing is sent for it.
    case invalid

    private static let type = "weblogin"

    /// The backend's codes are 43 base64url characters and it takes up to 128, so a longer one, or
    /// one with any other character, could only be unknown to it.
    private static let codeCharacters = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")

    /// `text` as scanned, typed or opened, when it is a sign-in link: the share host with
    /// `https://`, `http://` or no scheme, then `/WEBLOGIN` and an optional `/`, the host and the type
    /// in any letter case, and the code in the fragment as written. A query a chat app adds is
    /// dropped. Nil for anything else, another share type included.
    init?(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let address = trimmed.prefix { $0 != "#" && $0 != "?" }
        guard let (host, path) = Self.hostAndPath(address), host == Self.shareHost,
              path == Self.type || path == Self.type + "/" else { return nil }
        let code = trimmed.firstIndex(of: "#").map { trimmed[trimmed.index(after: $0)...] } ?? ""
        let isCode = (1...128).contains(code.count) && code.allSatisfy(Self.codeCharacters.contains)
        self = isCode ? .code(WebLoginCode(value: String(code))) : .invalid
    }

    /// The link the system opened the app with: a Universal Link on the share host, or the share
    /// page's `tigerduck://share/WEBLOGIN#<code>`, which stands for it.
    init?(_ url: URL) {
        let fragment = url.fragment(percentEncoded: true).map { "#" + $0 } ?? ""
        if url.scheme == ClassTableShareLink.scheme, url.host() == ClassTableShareLink.host {
            self.init(ClassTableShareCode.shareHost + url.path(percentEncoded: true) + fragment)
        } else if url.scheme?.lowercased() == "https", let host = url.host() {
            self.init("https://" + host + url.path(percentEncoded: true) + fragment)
        } else {
            return nil
        }
    }

    /// Whether `text` is a link of any type on the share host, as a class table's share code is.
    static func isShareLink(_ text: String) -> Bool {
        let address = text.trimmingCharacters(in: .whitespacesAndNewlines).prefix { $0 != "#" && $0 != "?" }
        return hostAndPath(address)?.host == shareHost
    }

    private static let shareHost = TLSPinMatcher.hostName(ClassTableShareCode.shareHostName)

    /// The host, normalized, and the lower-cased path after it, of `address` with or without its
    /// `https://` or `http://`.
    private static func hostAndPath(_ address: Substring) -> (host: String, path: String)? {
        let lowered = address.lowercased()
        let scheme = ["https://", "http://"].first { lowered.hasPrefix($0) }
        let rest = lowered.dropFirst(scheme?.count ?? 0)
        let host = rest.prefix { $0 != "/" }
        guard !host.isEmpty else { return nil }
        return (TLSPinMatcher.hostName(String(host)), String(rest.dropFirst(host.count + 1)))
    }
}
