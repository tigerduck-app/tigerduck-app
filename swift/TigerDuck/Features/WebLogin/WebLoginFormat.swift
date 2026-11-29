import Foundation

/// How the sign-in page writes what the browser told the backend.
enum WebLoginFormat {
    /// "Chrome on macOS", the browser alone, or "Unknown browser" (on its system, when known).
    static func device(_ client: WebClient) -> String {
        let browser = client.browser ?? String(localized: "web_login_unknown_browser")
        guard let os = client.os else { return browser }
        return String(format: String(localized: "web_login_browser_on_system"), browser, os)
    }

    /// An IPv4 /24 as its address with the last part hidden, `203.0.113.0/24` as `203.0.113.x`, and
    /// anything else, an IPv6 /48 above all, as given.
    static func network(_ network: String?) -> String {
        guard let network else { return String(localized: "web_login_unknown") }
        let parts = network.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4, parts[3] == "0/24",
              parts.prefix(3).allSatisfy({ (1...3).contains($0.count) && $0.allSatisfy(\.isASCIIDigit) })
        else { return network }
        return parts.prefix(3).joined(separator: ".") + ".x"
    }

    /// City, region and country, the country by its name in `locale`; "Location unknown" for none.
    static func place(_ client: WebClient, locale: Locale = .current) -> String {
        var parts: [String] = []
        // A city that is also its region's name ("Tokyo, Tokyo") is written once.
        for part in [client.city, client.region, client.country.map { countryName($0, locale: locale) }]
            .compactMap({ $0 }) where !parts.contains(part) {
            parts.append(part)
        }
        return parts.isEmpty ? String(localized: "web_login_location_unknown") : parts.joined(separator: ", ")
    }

    /// What the map's dot is labelled with: the city, else the region, else the country.
    static func mapLabel(_ client: WebClient, locale: Locale = .current) -> String? {
        client.city ?? client.region ?? client.country.map { countryName($0, locale: locale) }
    }

    /// `code`'s name in `locale`, as `JP` is "Japan" in English; the code itself for one Foundation
    /// does not know. Taiwan, Hong Kong and Macau always go by the app's own names, never the locale
    /// data's: some devices sold in China rename Taiwan in theirs, and theirs for the other two are
    /// the long "SAR China" ones.
    static func countryName(_ code: String, locale: Locale = .current) -> String {
        let region = code.uppercased()
        if var own = ownNames[region] {
            own.locale = locale
            return String(localized: own)
        }
        guard region.count == 2, region.allSatisfy(\.isASCIILetter),
              let name = locale.localizedString(forRegionCode: region), !name.isEmpty else { return code }
        return name
    }

    private static let ownNames: [String: LocalizedStringResource] = [
        "TW": "web_login_country_taiwan", "HK": "web_login_country_hong_kong", "MO": "web_login_country_macau",
    ]

    /// `seconds` left as `1:05`.
    static func countdown(_ seconds: Int) -> String {
        let left = max(seconds, 0)
        return String(format: "%d:%02d", left / 60, left % 60)
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
    var isASCIILetter: Bool { isASCII && isLetter }
}
