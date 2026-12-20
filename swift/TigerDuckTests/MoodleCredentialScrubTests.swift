import Foundation
import Testing
@testable import TigerDuck

struct MoodleCredentialScrubTests {
    private static let site = "https://moodle2.ntust.edu.tw"

    @Test("a URL loses token and wstoken parameters, whatever their place or case, and keeps the rest", arguments: [
        ("\(site)/pluginfile.php/31/a.pdf?token=SECRET", "\(site)/pluginfile.php/31/a.pdf"),
        ("\(site)/pluginfile.php/31/a.pdf?token=SECRET&forcedownload=1", "\(site)/pluginfile.php/31/a.pdf?forcedownload=1"),
        ("\(site)/pluginfile.php/31/a.pdf?forcedownload=1&wstoken=SECRET", "\(site)/pluginfile.php/31/a.pdf?forcedownload=1"),
        ("\(site)/pluginfile.php/31/a.pdf?TOKEN=SECRET#page=2", "\(site)/pluginfile.php/31/a.pdf#page=2"),
        ("\(site)/pluginfile.php/31/a.pdf?%74oken=SECRET&a=1", "\(site)/pluginfile.php/31/a.pdf?a=1"),
    ])
    func urlParameters(_ raw: String, _ expected: String) throws {
        let url = try #require(URL(string: raw))
        #expect(MoodleCredentialScrub.stripped(url).absoluteString == expected)
    }

    @Test("a URL loses a /wstoken/ segment, and the access key moves its file under pluginfile.php", arguments: [
        ("\(site)/pluginfile.php/wstoken/SECRET/31/a.png", "\(site)/pluginfile.php/31/a.png"),
        ("\(site)/tokenpluginfile.php/KEY123/31/mod_label/intro/a.png?forcedownload=1",
         "\(site)/pluginfile.php/31/mod_label/intro/a.png?forcedownload=1"),
        ("\(site)/%74okenpluginfile.php/KEY123/31/a.png", "\(site)/pluginfile.php/31/a.png"),
        ("https://other.example/page?ref=1", "https://other.example/page?ref=1"),
        ("https://forms.example/join?token=abc&wstoken=def", "https://forms.example/join?token=abc&wstoken=def"),
        ("https://forms.example/tokenpluginfile.php/k/1", "https://forms.example/tokenpluginfile.php/k/1"),
        ("https://MOODLE2.ntust.edu.tw./pluginfile.php/31/a.pdf?token=SECRET", "https://MOODLE2.ntust.edu.tw./pluginfile.php/31/a.pdf"),
        ("/pluginfile.php/31/a.pdf?token=SECRET", "/pluginfile.php/31/a.pdf"),
    ])
    func urlPaths(_ raw: String, _ expected: String) throws {
        let url = try #require(URL(string: raw))
        #expect(MoodleCredentialScrub.stripped(url).absoluteString == expected)
    }

    @Test("the string form drops token and wstoken after ?, & and &amp;, /wstoken/ segments and the access key", arguments: [
        ("a.pdf?token=S1&amp;forcedownload=1", "a.pdf?forcedownload=1"),
        ("a.pdf?forcedownload=1&token=S1", "a.pdf?forcedownload=1"),
        ("a.pdf?forcedownload=1&amp;wstoken=S1", "a.pdf?forcedownload=1"),
        ("a.pdf?token=S1", "a.pdf"),
        ("a.pdf?token=S1&wstoken=S2&x=1", "a.pdf?x=1"),
        ("/pluginfile.php/wstoken/S1/31/a.png", "/pluginfile.php/31/a.png"),
        ("/tokenpluginfile.php/KEY1/31/a.png", "/pluginfile.php/31/a.png"),
        ("Read the notes, no token here", "Read the notes, no token here"),
    ])
    func stringForm(_ raw: String, _ expected: String) {
        #expect(MoodleCredentialScrub.strippedText(raw) == expected)
    }

    @Test("HTML keeps no credential in a URL attribute, another attribute or text, entity-encoded names included")
    func html() throws {
        let raw = """
        <p>See <a href="\(Self.site)/webservice/pluginfile.php/31/a.pdf?token=SECRET1&amp;forcedownload=1">notes</a>
        <img src="\(Self.site)/tokenpluginfile.php/KEY123/31/mod_label/intro/a.png" alt="x?token=SECRET2">
        <a href="\(Self.site)/pluginfile.php/31/b.pdf?&#116;oken=SECRET3">b</a> or ?wstoken=SECRET4 in text</p>
        """

        let html = try #require(MoodleCredentialScrub.strippedHTML(raw))

        for secret in ["SECRET1", "SECRET2", "SECRET3", "SECRET4", "KEY123", "tokenpluginfile"] {
            #expect(!html.contains(secret), "\(secret) left in \(html)")
        }
        #expect(html.contains("\(Self.site)/webservice/pluginfile.php/31/a.pdf?forcedownload=1"))
        #expect(html.contains("\(Self.site)/pluginfile.php/31/mod_label/intro/a.png"))
    }

    @Test("the logger's redaction is the shared one")
    func logger() {
        #expect(AppLogger.scrubSensitive("GET /x?a=1 wstoken=abc /tokenpluginfile.php/KEY/1")
            == "GET /x?a=1 wstoken=*** /tokenpluginfile.php/***/1")
    }

    @Test("percent escapes decode one by one, past a stray percent sign and a second layer")
    func decodedForms() {
        #expect(MoodleCredentialScrub.decodedForms("95% done %2574oken").contains("95% done token"))
        #expect(MoodleCredentialScrub.isCredentialName("WSTOKEN"))
        #expect(MoodleCredentialScrub.isCredentialName("%74oken"))
        #expect(!MoodleCredentialScrub.isCredentialName("tokens"))
    }

    @Test("text keeps another site's link as written and loses the site's credentials")
    func textKeepsOtherSites() {
        let text = "Form https://forms.example/f?token=abc, https://zh.wikipedia.org/wiki/臺灣 and \(Self.site)/pluginfile.php/1/a.pdf?token=SECRET9"

        let scrubbed = MoodleCredentialScrub.strippedTextKeepingOtherSites(text)

        #expect(scrubbed.contains("https://forms.example/f?token=abc,"))
        #expect(scrubbed.contains("https://zh.wikipedia.org/wiki/臺灣"))
        #expect(!scrubbed.contains("SECRET9"))
    }
}
