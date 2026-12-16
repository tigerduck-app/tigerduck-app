#if os(iOS)
import Testing
import WebKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct BrowserSignInReturnTests {
    private final class MainFrame: WKFrameInfo {
        override var isMainFrame: Bool { true }
    }

    private final class Action: WKNavigationAction {
        private let url: URL
        private let type: WKNavigationType
        private let frame = MainFrame()

        init(_ address: String, _ type: WKNavigationType = .other) {
            url = URL(string: address)!
            self.type = type
            super.init()
        }

        override var request: URLRequest { URLRequest(url: url) }
        override var navigationType: WKNavigationType { type }
        override var targetFrame: WKFrameInfo? { frame }
    }

    /// WebKit frees a navigation action's and a frame's own storage, which these never set up.
    private static var kept: [AnyObject] = []

    private static let list = "https://stuinfosys.ntust.edu.tw/JudgeCourseServ/"
    private static let ssoForm = "https://ssoam2.ntust.edu.tw/account/login?ReturnUrl=%2Fconnect%2Fauthorize"

    @MainActor
    private struct Browser {
        let page = BrowserPage()
        let navigator: BrowserNavigator
        let webView = WKWebView()

        init() {
            navigator = BrowserNavigator(page: page, auth: nil)
        }

        func decide(_ steps: [Action]) async -> [WKNavigationActionPolicy] {
            BrowserSignInReturnTests.kept += steps
            var policies: [WKNavigationActionPolicy] = []
            for step in steps {
                policies.append(await withCheckedContinuation { continuation in
                    navigator.webView(webView, decidePolicyFor: step, preferences: WKWebpagePreferences()) { policy, _ in
                        continuation.resume(returning: policy)
                    }
                })
            }
            return policies
        }
    }

    @Test("a sign-in goes back to the page asked for, not to the site's sign-in route it was redirected through")
    func redirectsKeepThePageAskedFor() async {
        let browser = Browser()
        let policies = await browser.decide([
            Action(Self.list),
            Action("https://stuinfosys.ntust.edu.tw/JudgeCourseServ/Home/Login?ReturnUrl=%2fJudgeCourseServ%2f"),
            Action("https://ssoam2.ntust.edu.tw/connect/authorize?client_id=JudgeCourseServ"),
            Action(Self.ssoForm),
        ])

        #expect(policies == [.allow, .allow, .allow, .cancel])
        #expect(browser.page.signIn.target == URL(string: Self.list))
    }

    @Test("a redirect to another site goes back to that site's page, as Moodle's sign-in takes only a Moodle page")
    func anotherSiteTakesOver() async {
        let browser = Browser()
        let course = "https://moodle2.ntust.edu.tw/course/view.php?id=2"
        let policies = await browser.decide([
            Action("https://stuinfosys.ntust.edu.tw/StudentInformation/", .linkActivated),
            Action(course),
            Action("https://moodle2.ntust.edu.tw/login/index.php"),
        ])

        #expect(policies == [.allow, .allow, .cancel])
        #expect(browser.page.signIn.target == URL(string: course))
    }

    @Test("a link tapped while a page loads starts a new navigation, whose page a sign-in goes back to")
    func aTapStartsANewNavigation() async {
        let browser = Browser()
        let tapped = "https://stuinfosys.ntust.edu.tw/StudentInformation/"
        let policies = await browser.decide([
            Action(Self.list),
            Action(tapped, .linkActivated),
            Action(Self.ssoForm),
        ])

        #expect(policies == [.allow, .allow, .cancel])
        #expect(browser.page.signIn.target == URL(string: tapped))
    }

    @Test("the cancellation of a navigation a tap replaced keeps the tapped page")
    func aReplacedNavigationKeepsTheNewPage() async {
        let browser = Browser()
        _ = await browser.decide([
            Action("https://stuinfosys.ntust.edu.tw/StudentInformation/", .linkActivated),
            Action(Self.list, .linkActivated),
        ])
        browser.navigator.webView(browser.webView, didFailProvisionalNavigation: nil, withError: URLError(.cancelled))
        let policies = await browser.decide([
            Action("https://stuinfosys.ntust.edu.tw/JudgeCourseServ/Home/Login?ReturnUrl=%2fJudgeCourseServ%2f"),
            Action(Self.ssoForm),
        ])

        #expect(policies == [.allow, .cancel])
        #expect(browser.page.signIn.target == URL(string: Self.list))
    }

    @Test("a navigation that committed or failed leaves nothing for the next one, such as a page's script or a retry",
          arguments: [false, true])
    func anEndedNavigationIsForgotten(failed: Bool) async {
        let browser = Browser()
        _ = await browser.decide([Action(Self.list)])
        if failed {
            browser.navigator.webView(browser.webView, didFailProvisionalNavigation: nil, withError: URLError(.notConnectedToInternet))
        } else {
            browser.navigator.webView(browser.webView, didCommit: nil)
        }
        let next = "https://stuinfosys.ntust.edu.tw/StudentInformation/"
        let policies = await browser.decide([Action(next), Action(Self.ssoForm)])

        #expect(policies == [.allow, .cancel])
        #expect(browser.page.signIn.target == URL(string: next))
    }
}
#endif
