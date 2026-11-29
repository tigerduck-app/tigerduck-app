import Foundation
import Testing
@testable import TigerDuck

/// How the sign-in page writes what the browser told the backend.
@MainActor
struct WebLoginFormatTests {
    private let english = Locale(identifier: "en")

    private func client(
        browser: String? = nil, os: String? = nil, city: String? = nil, region: String? = nil,
        country: String? = nil, network: String? = nil
    ) -> WebClient {
        WebClient(browser: browser, os: os, city: city, region: region, country: country, network: network)
    }

    private func appString(_ key: String, in language: String) throws -> String {
        let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"), "\(language)")
        let bundle = try #require(Bundle(path: path))
        return bundle.localizedString(forKey: key, value: "missing", table: nil)
    }

    @Test("the device is the browser on its system, or an unknown browser")
    func device() {
        let on = String(localized: "web_login_browser_on_system")
        let unknown = String(localized: "web_login_unknown_browser")
        #expect(WebLoginFormat.device(client(browser: "Chrome", os: "macOS")) == String(format: on, "Chrome", "macOS"))
        #expect(WebLoginFormat.device(client(browser: "Safari")) == "Safari")
        #expect(WebLoginFormat.device(client(os: "Windows")) == String(format: on, unknown, "Windows"))
        #expect(WebLoginFormat.device(client()) == unknown)
    }

    @Test("an IPv4 network hides its last part, and an IPv6 one shows its prefix as given")
    func network() {
        #expect(WebLoginFormat.network("203.0.113.0/24") == "203.0.113.x")
        #expect(WebLoginFormat.network("127.0.0.0/24") == "127.0.0.x")
        #expect(WebLoginFormat.network("2001:db8:1234::/48") == "2001:db8:1234::/48")
        #expect(WebLoginFormat.network("1.2.3.10/24") == "1.2.3.10/24")
        #expect(WebLoginFormat.network(nil) == String(localized: "web_login_unknown"))
    }

    @Test("the place is the city, the region and the country by its name in the locale")
    func place() {
        let taiwan = String(localized: "web_login_country_taiwan")
        let taipei = client(city: "Taipei", region: "Taipei City", country: "TW")
        #expect(WebLoginFormat.place(taipei, locale: english) == "Taipei, Taipei City, \(taiwan)")
        let japanese = Locale(identifier: "ja")
        var tokyo = taipei
        tokyo.country = "JP"
        #expect(WebLoginFormat.place(tokyo, locale: japanese) == "Taipei, Taipei City, 日本")
        #expect(WebLoginFormat.place(client(country: "JP"), locale: english) == "Japan")
        #expect(WebLoginFormat.place(client(city: "Tokyo", region: "Tokyo", country: "JP"), locale: english) == "Tokyo, Japan")
        #expect(WebLoginFormat.place(client(country: "DE"), locale: Locale(identifier: "de")) == "Deutschland")
    }

    @Test("no city, region or country is an unknown location")
    func unknownPlace() {
        #expect(WebLoginFormat.place(client(network: "203.0.113.0/24"), locale: english)
            == String(localized: "web_login_location_unknown"))
    }

    @Test("Taiwan, Hong Kong and Macau go by the app's own names in every locale, whatever its locale data says",
          arguments: ["en", "zh-Hant", "zh-Hans", "zh_CN", "ja", "ko", "de", "fr", "yue-HK", "en_US_POSIX"])
    func ownNames(identifier: String) {
        let locale = Locale(identifier: identifier)
        for (code, key) in [("TW", "web_login_country_taiwan"), ("tw", "web_login_country_taiwan"),
                            ("HK", "web_login_country_hong_kong"), ("mo", "web_login_country_macau")] {
            var own = LocalizedStringResource(String.LocalizationValue(key))
            own.locale = locale
            #expect(WebLoginFormat.countryName(code, locale: locale) == String(localized: own), "\(code) \(identifier)")
        }
    }

    @Test("the own names are the app-translation ones in each language")
    func ownNamesPerLanguage() throws {
        let expected = [
            "en": ("Taiwan", "Hong Kong", "Macau"), "zh-Hant": ("台灣", "香港", "澳門"), "zh-Hans": ("台湾", "香港", "澳门"),
            "ja": ("台湾", "香港", "マカオ"), "ko": ("대만", "홍콩", "마카오"), "de": ("Taiwan", "Hongkong", "Macao"),
        ]
        for (language, names) in expected {
            #expect(try appString("web_login_country_taiwan", in: language) == names.0, "\(language)")
            #expect(try appString("web_login_country_hong_kong", in: language) == names.1, "\(language)")
            #expect(try appString("web_login_country_macau", in: language) == names.2, "\(language)")
            let locale = Locale(identifier: language)
            #expect(WebLoginFormat.countryName("TW", locale: locale) == names.0, "\(language)")
            #expect(WebLoginFormat.countryName("HK", locale: locale) == names.1, "\(language)")
            #expect(WebLoginFormat.countryName("MO", locale: locale) == names.2, "\(language)")
        }
    }

    @Test("every other country is Foundation's name for it, and a code Foundation does not know is shown as sent")
    func otherCountries() {
        #expect(WebLoginFormat.countryName("CN", locale: english) == english.localizedString(forRegionCode: "CN"))
        #expect(WebLoginFormat.countryName("jp", locale: english) == "Japan")
        #expect(WebLoginFormat.countryName("Q1", locale: english) == "Q1")
        #expect(WebLoginFormat.countryName("XYZ", locale: english) == "XYZ")
    }

    @Test("the map's label is the city, else the region, else the country")
    func mapLabel() {
        #expect(WebLoginFormat.mapLabel(client(city: "Taipei", region: "Taipei City", country: "TW"), locale: english) == "Taipei")
        #expect(WebLoginFormat.mapLabel(client(region: "Taipei City", country: "TW"), locale: english) == "Taipei City")
        #expect(WebLoginFormat.mapLabel(client(country: "TW"), locale: english) == String(localized: "web_login_country_taiwan"))
        #expect(WebLoginFormat.mapLabel(client(), locale: english) == nil)
    }

    @Test("the countdown reads minutes and seconds")
    func countdown() {
        #expect(WebLoginFormat.countdown(120) == "2:00")
        #expect(WebLoginFormat.countdown(65) == "1:05")
        #expect(WebLoginFormat.countdown(-3) == "0:00")
    }
}
