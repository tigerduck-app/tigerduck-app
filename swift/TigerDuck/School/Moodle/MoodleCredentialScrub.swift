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
            let names = decodedForms(segments[index]).map { $0.lowercased() }
            if names.contains("wstoken"), index + 1 < segments.count {
                segments.removeSubrange(index...(index + 1))
                changed = true
            } else if names.contains("tokenpluginfile.php"), index + 1 < segments.count {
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
                        ?? strippedText(withoutUserInfoText(decodedForms(value).last ?? value))
                    : strippedTextKeepingOtherSites(value)
                if scrubbed != value { _ = try? element.attr(key, scrubbed) }
            }
            for node in element.textNodes() {
                let text = node.getWholeText()
                let scrubbed = strippedTextKeepingOtherSites(text)
                if scrubbed != text { _ = node.text(scrubbed) }
            }
        }
        return try? body.html()
    }

    private static let urlAttributes: Set<String> = ["href", "src", "poster", "data", "action", "cite", "background"]

    static func isCredentialName(_ encoded: String) -> Bool {
        decodedForms(encoded).contains { parameterNames.contains($0.lowercased()) }
    }

    /// `value` and each further percent-decoding of it, up to three. Each valid escape is decoded
    /// and a stray `%` kept, where `removingPercentEncoding` gives up on the whole string.
    static func decodedForms(_ value: String) -> [String] {
        var forms = [value]
        while forms.count < 4, let last = forms.last {
            let next = tolerantlyDecoded(last)
            if next == last { break }
            forms.append(next)
        }
        return forms
    }

    private static func tolerantlyDecoded(_ value: String) -> String {
        guard value.contains("%") else { return value }
        let bytes = Array(value.utf8)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        var index = 0
        while index < bytes.count {
            if bytes[index] == UInt8(ascii: "%"), index + 2 < bytes.count,
               let high = hexValue(bytes[index + 1]), let low = hexValue(bytes[index + 2]) {
                out.append(high << 4 | low)
                index += 3
            } else {
                out.append(bytes[index])
                index += 1
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): byte - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"): byte - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"): byte - UInt8(ascii: "A") + 10
        default: nil
        }
    }

    /// Text with the site's credentials removed and links to other sites left as written, apart
    /// from their user information: a `token` parameter there is not Moodle's.
    static func strippedTextKeepingOtherSites(_ value: String, siteURL: URL = AppConstants.moodleBaseURL) -> String {
        guard let pattern = try? NSRegularExpression(pattern: #"https?://[^\s<>"']+"#, options: [.caseInsensitive]) else {
            return strippedText(value)
        }
        let text = value as NSString
        var result = ""
        var last = 0
        for match in pattern.matches(in: value, range: NSRange(location: 0, length: text.length)) {
            result += strippedText(text.substring(with: NSRange(location: last, length: match.range.location - last)))
            let link = text.substring(with: match.range)
            if let url = URL(string: link), let host = url.host, !host.isEmpty,
               TLSPinMatcher.hostName(host) != siteURL.host.map(TLSPinMatcher.hostName) {
                result += withoutUserInfoText(link)
            } else {
                result += strippedText(withoutUserInfoText(link))
            }
            last = match.range.location + match.range.length
        }
        return result + strippedText(text.substring(from: last))
    }

    private static func withoutUserInfoText(_ value: String) -> String {
        value.replacingOccurrences(of: #"(?<=//)[^/?#@\s]*@"#, with: "", options: .regularExpression)
    }

    private static func replacing(_ value: String, _ rules: [(String, String)]) -> String {
        rules.reduce(value) { text, rule in
            text.replacingOccurrences(of: rule.0, with: rule.1, options: [.regularExpression, .caseInsensitive])
        }
    }
}
