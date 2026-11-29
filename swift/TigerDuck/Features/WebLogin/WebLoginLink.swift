import Foundation

/// A TigerDuck Web sign-in link, `<site>/WEBLOGIN#<code>`, as read: the site is the one whose page
/// shows the QR code, `https://web.tigerduck.app` (`site`).
nonisolated enum WebLoginLink: Hashable, Sendable {
    case code(WebLoginCode)
    /// A sign-in link with no code, or with one no pairing has: nothing is sent for it.
    case invalid

    private static let path = "weblogin"

    /// The backend's codes are 43 base64url characters and it takes up to 128, so a longer one, or
    /// one with any other character, could only be unknown to it.
    private static let codeCharacters = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")

    /// The TigerDuck Web site whose sign-in links this build reads (`AppURLs.web`).
    static let site = AppURLs.web

    /// `text` as scanned, typed or opened, when it is a sign-in link: `site`'s host and port with
    /// `https://`, `http://` or no scheme, then `/WEBLOGIN` and an optional `/`, the host and the path
    /// in any letter case, and the code in the fragment as written. A query a chat app adds is
    /// dropped. Nil for anything else, the share host's links included.
    init?(_ text: String, site: URL = WebLoginLink.site) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let address = trimmed.prefix { $0 != "#" && $0 != "?" }
        guard let (place, path) = Self.placeAndPath(address, scheme: site.scheme?.lowercased()),
              place == Self.place(of: site),
              path == Self.path || path == Self.path + "/" else { return nil }
        let code = trimmed.firstIndex(of: "#").map { trimmed[trimmed.index(after: $0)...] } ?? ""
        let isCode = (1...128).contains(code.count) && code.allSatisfy(Self.codeCharacters.contains)
        self = isCode ? .code(WebLoginCode(value: String(code))) : .invalid
    }

    /// The link the system opened the app with: a Universal Link on `site`. A share host link,
    /// `tigerduck://share/WEBLOGIN` included, is the import's to answer.
    init?(_ url: URL, site: URL = WebLoginLink.site) {
        guard url.scheme?.lowercased() == "https", let host = url.host() else { return nil }
        let bare = host.hasPrefix("[") && host.hasSuffix("]") ? String(host.dropFirst().dropLast()) : host
        let bracketed = bare.contains(":") ? "[" + bare + "]" : bare
        let port = url.port.map { ":\($0)" } ?? ""
        let fragment = url.fragment(percentEncoded: true).map { "#" + $0 } ?? ""
        self.init("https://" + bracketed + port + url.path(percentEncoded: true) + fragment, site: site)
    }

    /// Whether `text` is a link of any type on the share host, as a class table's share code is.
    static func isShareLink(_ text: String) -> Bool {
        let address = text.trimmingCharacters(in: .whitespacesAndNewlines).prefix { $0 != "#" && $0 != "?" }
        return placeAndPath(address, scheme: "https")?.place.host == shareHost
    }

    private static let shareHost = TLSPinMatcher.hostName(ClassTableShareCode.shareHostName)

    /// Where a link points: its host, normalized, and its port, none when it is the one its scheme
    /// gives by default (443 for `https`, 80 for `http`).
    private struct Place: Equatable {
        let host: String
        let port: Int?

        init(host: String, port: Int?, scheme: String?) {
            let bare = host.hasPrefix("[") && host.hasSuffix("]") ? String(host.dropFirst().dropLast()) : host
            self.host = TLSPinMatcher.hostName(bare)
            self.port = port == ["https": 443, "http": 80][scheme ?? ""] ? nil : port
        }
    }

    private static func place(of site: URL) -> Place {
        Place(host: site.host() ?? "", port: site.port, scheme: site.scheme?.lowercased())
    }

    /// Where `address` points, with or without its `https://` or `http://`, and the lower-cased path
    /// after it: a port is read against its own scheme, or `scheme` when it names none. Nil without
    /// a host, or with a port that is not a number.
    private static func placeAndPath(_ address: Substring, scheme defaultScheme: String?) -> (place: Place, path: String)? {
        let lowered = address.lowercased()
        let named = ["https", "http"].first { lowered.hasPrefix($0 + "://") }
        let scheme = named ?? defaultScheme
        let rest = lowered.dropFirst(named.map { $0.count + 3 } ?? 0)
        let authority = rest.prefix { $0 != "/" }
        // The port follows the last colon, outside an IPv6 address's brackets.
        var host = authority
        var port: Int?
        if let colon = authority.lastIndex(of: ":"), !authority[colon...].contains("]") {
            guard let number = Int(authority[authority.index(after: colon)...]) else { return nil }
            host = authority[..<colon]
            port = number
        }
        guard !host.isEmpty else { return nil }
        return (Place(host: String(host), port: port, scheme: scheme), String(rest.dropFirst(authority.count + 1)))
    }
}
