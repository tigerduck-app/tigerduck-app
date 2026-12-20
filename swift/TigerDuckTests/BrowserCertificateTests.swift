#if os(iOS)
import Foundation
import Security
import Testing
@testable import TigerDuck

struct BrowserCertificateTests {
    @Test func aServedLeafShowsWhoItIsForAndWhoIssuedIt() throws {
        let der = TLSPinningDelegateTests.cyberChain[0]
        let certificate = try #require(SecCertificateCreateWithData(nil, Data(der) as CFData))

        let shown = BrowserCertificate(id: 0, certificate)

        #expect(shown.subject == .init(
            commonName: "cardsystem.ntust.edu.tw",
            organization: "National Taiwan University of Science and Technology"
        ))
        #expect(shown.issuer == .init(commonName: "TWCA SSL Certification Authority", organization: "TAIWAN-CA"))
        let validity = try #require(shown.notBefore).distance(to: try #require(shown.notAfter))
        #expect(validity > 0)
        #expect(shown.sha256.split(separator: ":").count == 32)
        #expect(shown.title == "cardsystem.ntust.edu.tw")
    }

    @Test func aRootIsIssuedByItself() throws {
        let names = try #require(BrowserCertificate.names(in: TLSPinningDelegateTests.twcaGlobalRoot))
        #expect(names.subject == names.issuer)
        #expect(names.subject.commonName == "TWCA Global Root CA")
    }

    @Test func bytesThatAreNoCertificateGiveNoNames() {
        #expect(BrowserCertificate.names(in: []) == nil)
        #expect(BrowserCertificate.names(in: [0x30, 0x82, 0xFF]) == nil)
        #expect(BrowserCertificate.names(in: [0x30, 0x03, 0x02, 0x01, 0x00]) == nil)
    }
}

@MainActor
struct BrowserConnectionTests {
    @Test func onlyAPageLoadedOverATrustedConnectionIsSecure() {
        #expect(BrowserPage.connection(failure: nil, hasTrust: true) == .secure)
        #expect(BrowserPage.connection(failure: nil, hasTrust: false) == .unknown)
        #expect(BrowserPage.connection(failure: .certificate(host: "moodle2.ntust.edu.tw"), hasTrust: true) == .refused)
        #expect(BrowserPage.connection(failure: .unreachable(host: "moodle2.ntust.edu.tw"), hasTrust: true) == .unknown)
    }

    @Test("the address shows a lock only for a page loaded wholly over a trusted connection, and warns for an unsafe one")
    func addressMark() throws {
        let https = try #require(URL(string: "https://moodle2.ntust.edu.tw/"))
        let http = try #require(URL(string: "http://www.ntust.edu.tw/"))
        func mark(_ connection: BrowserPage.Connection, atRisk: Bool = false, _ url: URL?, allSecure: Bool) -> BrowserPage.AddressMark {
            BrowserPage.addressMark(connection: connection, isAtRisk: atRisk, url: url, hasOnlySecureContent: allSecure)
        }
        #expect(mark(.secure, https, allSecure: true) == .lock)
        #expect(mark(.secure, https, allSecure: false) == .none)
        #expect(mark(.unknown, https, allSecure: false) == .none)
        #expect(mark(.unknown, nil, allSecure: false) == .none)
        #expect(mark(.secure, http, allSecure: false) == .warning)
        #expect(mark(.unknown, http, allSecure: false) == .warning)
        #expect(mark(.refused, https, allSecure: true) == .warning)
        #expect(mark(.unknown, atRisk: true, https, allSecure: true) == .warning)
    }

    @Test func noPageIsSecureInABrowserThatOpenedOneAtRisk() {
        #expect(BrowserPage.connection(failure: nil, hasTrust: true, isAtRisk: true) == .unknown)
        #expect(BrowserPage.connection(failure: .certificate(host: "i.ntust.edu.tw"), hasTrust: true, isAtRisk: true) == .refused)
    }

    @Test func aDownloadRefusedForItsCertificateSaysSoAndNamesTheHostThatSentIt() {
        let refused = NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled, userInfo: [
            NSURLErrorFailingURLErrorKey: URL(string: "https://files.ntust.edu.tw/a.pdf")!,
        ])
        #expect(BrowserPage.Failure.download(refused, refusedHosts: ["files.ntust.edu.tw"], requestedHost: "moodle2.ntust.edu.tw")
            == .certificate(host: "files.ntust.edu.tw"))
        #expect(BrowserPage.Failure.download(refused, refusedHosts: [], requestedHost: "moodle2.ntust.edu.tw")
            == .unreachable(host: "moodle2.ntust.edu.tw"))
        let offline = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)
        #expect(BrowserPage.Failure.download(offline, refusedHosts: [], requestedHost: "moodle2.ntust.edu.tw")
            == .unreachable(host: "moodle2.ntust.edu.tw"))
    }

    @Test func retryLoadsAFailedDownloadRatherThanThePageItStartedFrom() {
        let page = URL(string: "https://moodle2.ntust.edu.tw/course/view.php?id=1")!
        let file = URLRequest(url: URL(string: "https://moodle2.ntust.edu.tw/pluginfile.php/1/duck.zip")!)
        #expect(BrowserPage.retryRequest(failedDownload: file, address: page) == file)
        #expect(BrowserPage.retryRequest(failedDownload: nil, address: page) == URLRequest(url: page))
        #expect(BrowserPage.retryRequest(failedDownload: nil, address: nil) == nil)
    }
}

struct BrowserChromeCollapseTests {
    @Test func scrollingDownHidesTheChromeAndUpBringsItBack() {
        var chrome = BrowserChromeCollapse()
        chrome.scrolled(to: 100)
        #expect(chrome.isCollapsed)
        chrome.scrolled(to: 300)
        #expect(chrome.isCollapsed)
        chrome.scrolled(to: 290)
        #expect(!chrome.isCollapsed)
    }

    @Test func jitterAndTheTopOfThePageChangeNothing() {
        var chrome = BrowserChromeCollapse()
        chrome.scrolled(to: 30)
        #expect(!chrome.isCollapsed)
        chrome.scrolled(to: 200)
        chrome.scrolled(to: 202)
        #expect(chrome.isCollapsed)
        chrome.scrolled(to: 199)
        #expect(chrome.isCollapsed)
    }

    @Test func tappingTheCapsuleBringsTheChromeBack() {
        var chrome = BrowserChromeCollapse()
        chrome.scrolled(to: 200)
        chrome.expand()
        #expect(!chrome.isCollapsed)
    }
}
#endif
