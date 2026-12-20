import Foundation
import SwiftSoup

/// The places a Moodle credential rides in a URL: `token` and `wstoken` parameters, a
/// `/wstoken/<token>` segment, and the private access key in `/tokenpluginfile.php/<key>/`.
nonisolated enum MoodleCredentialScrub {
    static let parameterNames: Set<String> = ["token", "wstoken"]

    /// The value with each credential masked, for a log line.
    static func redacted(_ value: String) -> String {
        replacing(value, [
            (#"(wstoken|token)=[^&\s"']+"#, "$1=***"),
            (#"/wstoken/[A-Za-z0-9+/=_-]+"#, "/wstoken/***"),
            (#"/tokenpluginfile\.php/(?!wstoken/)[^/\s?#"']+"#, "/tokenpluginfile.php/***"),
        ])
    }

    /// A site `url` without its credentials and otherwise unchanged, the key's file under
    /// `/pluginfile.php/`; another host's URL loses only its user information. Names and segments
    /// compare after percent-decoding.
    static func stripped(_ url: URL, siteURL: URL = AppConstants.moodleBaseURL) -> URL {
        let url = withoutUserInfo(url)
        if let host = url.host, !host.isEmpty,
           TLSPinMatcher.hostName(host) != siteURL.host.map(TLSPinMatcher.hostName) {
            return url
        }
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        if let items = components.percentEncodedQueryItems {
            let kept = items.filter { !isCredentialName($0.name) }
            if kept.count != items.count { components.percentEncodedQueryItems = kept.isEmpty ? nil : kept }
        }
        var segments = components.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        var index = 0
        var changed = false
        while index < segments.count {
            let name = (segments[index].removingPercentEncoding ?? segments[index]).lowercased()
            if name == "wstoken", index + 1 < segments.count {
                segments.removeSubrange(index...(index + 1))
                changed = true
            } else if name == "tokenpluginfile.php", index + 1 < segments.count {
                segments.replaceSubrange(index...(index + 1), with: ["pluginfile.php"])
                changed = true
                index += 1
            } else {
                index += 1
            }
        }
        if changed { components.percentEncodedPath = segments.joined(separator: "/") }
        return components.url ?? url
    }

    private static func withoutUserInfo(_ url: URL) -> URL {
        guard url.user != nil || url.password != nil,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        components.percentEncodedUser = nil
        components.percentEncodedPassword = nil
        return components.url ?? url
    }

    /// The string form, for text that is not one URL. The backend applies the same expressions, so
    /// a report version computed after it matches the backend's (`MoodlePageTextVersions.json`).
    static func strippedText(_ value: String) -> String {
        replacing(value, [
            (#"/tokenpluginfile\.php/[^/?#"'\s<>]+/"#, "/pluginfile.php/"),
            (#"/wstoken/[^/?#"'\s<>]+"#, ""),
            (#"(?:&amp;|&)(?:ws)?token=[^&#"'\s<>]*"#, ""),
            (#"\?(?:ws)?token=[^&#"'\s<>]*(?:&amp;|&)"#, "?"),
            (#"\?(?:ws)?token=[^&#"'\s<>]*"#, ""),
        ])
    }

    /// `html` with every Moodle credential removed from its attributes and text, or nil when it
    /// cannot be parsed.
    static func strippedHTML(_ html: String) -> String? {
        guard let document = try? SwiftSoup.parseBodyFragment(html), let body = document.body(),
              let elements = try? body.getAllElements() else { return nil }
        document.outputSettings().prettyPrint(pretty: false)
        for element in elements.array() {
            for attribute in element.getAttributes()?.asList() ?? [] {
                let key = attribute.getKey()
                let value = attribute.getValue()
                let scrubbed = urlAttributes.contains(key.lowercased())
                    ? URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines)).map { stripped($0).absoluteString }
                        ?? strippedText(value)
                    : strippedText(value)
                if scrubbed != value { _ = try? element.attr(key, scrubbed) }
            }
            for node in element.textNodes() {
                let text = node.getWholeText()
                let scrubbed = strippedText(text)
                if scrubbed != text { _ = node.text(scrubbed) }
            }
        }
        return try? body.html()
    }

    private static let urlAttributes: Set<String> = ["href", "src", "poster", "data", "action", "cite", "background"]

    private static func isCredentialName(_ encoded: String) -> Bool {
        parameterNames.contains((encoded.removingPercentEncoding ?? encoded).lowercased())
    }

    private static func replacing(_ value: String, _ rules: [(String, String)]) -> String {
        rules.reduce(value) { text, rule in
            text.replacingOccurrences(of: rule.0, with: rule.1, options: [.regularExpression, .caseInsensitive])
        }
    }
}
