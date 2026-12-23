import Foundation
import SwiftSoup
import Testing
@testable import TigerDuck

enum SSOPageFixtures {
    static let ssoam2LoginURL = URL(
        string: "https://ssoam2.ntust.edu.tw/account/login?ReturnUrl=%2Fconnect%2Fauthorize%2Fcallback"
    )!

    static let ssoam2Login = """
    <!DOCTYPE html>
    <html lang="zh-Hant">
    <head><meta charset="utf-8"><title>國立臺灣科技大學 單一登入</title></head>
    <body>
      <form id="logoutForm" action="/account/logout" method="post">
        <input name="__RequestVerificationToken" type="hidden" value="logout-token" />
      </form>
      <form id="loginForm" action="/account/login?ReturnUrl=%2Fconnect%2Fauthorize%2Fcallback" method="post">
        <input name="__RequestVerificationToken" type="hidden" value="anti&amp;forgery" />
        <input id="Username" name="Username" type="text" value="" />
        <input id="Password" name="Password" type="password" />
        <input name="captcha" type="hidden" value="" />
        <input name="ClientId" type="hidden" value="courseselection" />
        <input name="ReturnUrl" type="hidden" value="/connect/authorize/callback?client_id=courseselection" />
        <input type="submit" value="登入" />
      </form>
    </body>
    </html>
    """

    static let ssoam2WrongPassword = "帳號或密碼輸入錯誤。(The username or password is incorrect.)"
    static let ssoam2LoginRejected = ssoam2Login.replacingOccurrences(
        of: #"<input id="Password" name="Password" type="password" />"#,
        with: #"<input id="Password" name="Password" type="password" />"#
            + #"<div class="text-danger">帳號或密碼輸入錯誤。(The username or password is incorrect.)</div>"#
    )

    static let oidcBridge = """
    <html><head><title>Working...</title></head>
    <body onload="javascript:document.forms[0].submit()">
      <form method="post" action="https://courseselection.ntust.edu.tw/signin-oidc">
        <input type="hidden" name="code" value="auth-code" />
        <input type="hidden" name="scope" value="openid profile" />
        <input type="hidden" name="state" value="state-value" />
        <input type="hidden" name="session_state" value="session-state" />
        <input type="hidden" name="iss" value="https://ssoam2.ntust.edu.tw" />
        <noscript><button type="submit">Continue</button></noscript>
      </form>
    </body></html>
    """

    static let samlBridge = """
    <html><body>
      <form method="post" action="https://stuinfosys.ntust.edu.tw/Shibboleth.sso/SAML2/POST">
        <input type="hidden" name="SAMLResponse" value="PHNhbWw+" />
        <input type="hidden" name="RelayState" value="relay" />
      </form>
    </body></html>
    """

    static let maintenance = """
    <!DOCTYPE html>
    <html><head><title>系統維護中</title></head>
    <body>
      <h1>系統維護中</h1>
      <p>The system is under maintenance. Please come back later.</p>
    </body></html>
    """

    static let netIQLoginURL = URL(string: "https://ssoam.ntust.edu.tw/nidp/app/login?sid=0")!

    static let netIQLogin = """
    <html><head><title>NetIQ Access Manager</title></head>
    <body>
      <form id="IDPLogin" name="IDPLogin" method="POST" action="https://ssoam.ntust.edu.tw/nidp/app/login?sid=0">
        <input type="text" id="Ecom_User_ID" name="Ecom_User_ID" value="" />
        <input type="password" id="Ecom_Password" name="Ecom_Password" />
        <button class="g-recaptcha" data-sitekey="site-key" data-callback="onSubmit"
          data-bind="loginButton2">Login</button>
      </form>
    </body></html>
    """
}

@MainActor
struct HTMLParserTests {
    private typealias Pages = SSOPageFixtures

    @Test("the ssoam2 form counts as the sign-in page only on the ssoam2 host")
    func signInPageNeedsTheSSOHost() {
        #expect(HTMLParser.isSSOLoginPage(html: Pages.ssoam2Login, url: Pages.ssoam2LoginURL))
        let elsewhere = [
            "https://courseselection.ntust.edu.tw/",
            "https://ssoam2.ntust.edu.tw.example.com/account/login",
            "https://evil-ssoam2.ntust.edu.tw/account/login",
        ]
        for string in elsewhere {
            #expect(!HTMLParser.isSSOLoginPage(html: Pages.ssoam2Login, url: URL(string: string)!))
        }
    }

    @Test("only a sign-in form reads as the SSO body")
    func signInBody() {
        #expect(HTMLParser.looksLikeSSOLoginBody(Pages.ssoam2Login))
        let bareForm = #"<form action="/x"><input name="Username"><input name="Password"></form>"#
        #expect(HTMLParser.looksLikeSSOLoginBody(bareForm))

        let notSignIn = [
            Pages.oidcBridge, Pages.samlBridge, Pages.maintenance, Pages.netIQLogin,
            #"<form action="/x"><input name="Username"></form>"#,
            "",
        ]
        for html in notSignIn {
            #expect(!HTMLParser.looksLikeSSOLoginBody(html))
        }
        #expect(!HTMLParser.isSSOLoginPage(html: Pages.netIQLogin, url: Pages.netIQLoginURL))
    }

    @Test("field names in another case still read as the sign-in form, off the main actor too")
    func signInBodyInAnyCaseOffTheMainActor() async {
        let lowercase = #"<form action="/x"><input name="username"><input name="PASSWORD"></form>"#
        let found = await Task.detached {
            (HTMLParser.looksLikeSSOLoginBody(lowercase), HTMLParser.looksLikeSSOLoginBody(SSOPageFixtures.maintenance))
        }.value
        #expect(found == (true, false))
    }

    @Test("ssoam's NetIQ form is told apart from the ssoam2 form")
    func netIQSignInPage() {
        #expect(HTMLParser.isNetIQLoginPage(html: Pages.netIQLogin, url: Pages.netIQLoginURL))
        let fieldsOnly = #"<form action="/nidp/app/login"><input name="Ecom_User_ID"><input name="Ecom_Password"></form>"#
        #expect(HTMLParser.isNetIQLoginPage(html: fieldsOnly, url: Pages.netIQLoginURL))

        #expect(!HTMLParser.isNetIQLoginPage(html: Pages.netIQLogin, url: Pages.ssoam2LoginURL))
        #expect(!HTMLParser.isNetIQLoginPage(html: Pages.ssoam2Login, url: Pages.netIQLoginURL))
        #expect(!HTMLParser.isNetIQLoginPage(html: Pages.maintenance, url: Pages.netIQLoginURL))
        let userIdOnly = #"<form action="/nidp/app/login"><input name="Ecom_User_ID"></form>"#
        #expect(!HTMLParser.isNetIQLoginPage(html: userIdOnly, url: Pages.netIQLoginURL))
    }

    @Test("the sign-in form gives its action and every named input, entities decoded")
    func signInForm() throws {
        let form = try #require(HTMLParser.findFormById(Pages.ssoam2Login, id: "loginForm"))
        #expect(form.action == "/account/login?ReturnUrl=%2Fconnect%2Fauthorize%2Fcallback")
        #expect(form.inputs.map(\.name) == [
            "__RequestVerificationToken", "Username", "Password", "captcha", "ClientId", "ReturnUrl",
        ])
        #expect(form.inputs.first?.value == "anti&forgery")
        #expect(form.inputs.first(where: { $0.name == "Password" })?.value == "")
        #expect(HTMLParser.findFormById(Pages.ssoam2Login, id: "missing") == nil)
        #expect(HTMLParser.findFormById(Pages.maintenance, id: "loginForm") == nil)
    }

    @Test("the OIDC and SAML forms that carry a sign-in back are found")
    func bridgeForms() throws {
        let oidc = try #require(HTMLParser.findOIDCBridgeForm(Pages.oidcBridge))
        #expect(oidc.action == "https://courseselection.ntust.edu.tw/signin-oidc")
        #expect(oidc.inputs.map(\.name) == ["code", "scope", "state", "session_state", "iss"])
        #expect(oidc.inputs.first(where: { $0.name == "code" })?.value == "auth-code")

        let saml = try #require(HTMLParser.findOIDCBridgeForm(Pages.samlBridge))
        #expect(saml.action == "https://stuinfosys.ntust.edu.tw/Shibboleth.sso/SAML2/POST")
    }

    @Test("sign-in, sign-out and incomplete forms are not bridges")
    func notBridgeForms() {
        let notBridges = [
            Pages.ssoam2Login,
            Pages.maintenance,
            Pages.netIQLogin,
            #"<form action="/account/logout"><input name="code"><input name="state"><input name="iss"></form>"#,
            #"<form action=""><input name="id_token"></form>"#,
            #"<form action="/cb"><input name="code"><input name="state"></form>"#,
            #"<form action="/cb"><input name="id_token"><input name="Password"></form>"#,
        ]
        for html in notBridges {
            #expect(HTMLParser.findOIDCBridgeForm(html) == nil)
        }
    }

    @Test("a rejected sign-in gives the school's message as plain text")
    func loginErrorMessage() {
        #expect(HTMLParser.loginErrorMessage(in: Pages.ssoam2LoginRejected) == Pages.ssoam2WrongPassword)
        let summary = """
        <div class="validation-summary-errors"><ul>
          <li>帳號已鎖定，請 15 分鐘後再試</li>
        </ul></div>
        """
        #expect(HTMLParser.loginErrorMessage(in: summary) == "帳號已鎖定，請 15 分鐘後再試")
        let alert = """
        <div class="alert alert-danger">
          請輸入驗證碼 &amp; 再試一次
        </div>
        """
        #expect(HTMLParser.loginErrorMessage(in: alert) == "請輸入驗證碼 & 再試一次")
        let nested = #"<div class="alert alert-danger"><strong>錯誤</strong> 帳號已停用</div>"#
        #expect(HTMLParser.loginErrorMessage(in: nested) == "錯誤 帳號已停用")
    }

    @Test("an empty error element is passed over, and a page with no message gives none")
    func noLoginErrorMessage() {
        let emptyFieldError = #"<span class="field-validation-error"> </span>"#
            + #"<div class="validation-summary-errors"><ul><li>驗證碼錯誤</li></ul></div>"#
        #expect(HTMLParser.loginErrorMessage(in: emptyFieldError) == "驗證碼錯誤")
        let emptyOfTheSameClass = #"<span class="text-danger"></span><span class="text-danger">驗證碼錯誤</span>"#
        #expect(HTMLParser.loginErrorMessage(in: emptyOfTheSameClass) == "驗證碼錯誤")

        let noMessage = [
            Pages.ssoam2Login,
            Pages.maintenance,
            #"<span class="field-validation-valid" data-valmsg-for="Password"></span>"#,
            "",
        ]
        for html in noMessage {
            #expect(HTMLParser.loginErrorMessage(in: html) == nil)
        }
    }

    private static let pastTheLimit: [String] = {
        let text = "x<p>one</p> <b>t</b>wo 1 < 2 <3"
        let (divs, ends) = (String(repeating: "<DIV>", count: 600), String(repeating: "</div>", count: 600))
        let quoted = String(repeating: #"<div title="a > b" class=it's>"#, count: 600)
        let fonts = (0..<600).map { "<p><font color=\($0)></p>" }.joined()
        return [
            quoted + "<script>hidden</script>" + text,
            "<!-- " + ends + divs + " --!>" + divs + text + ends,
            divs + #"<style>/* <div x=" <!-- */</STYLE>"# + text,
            divs + #"<style>/* </styles><p title="> */</style>"# + text,
            divs + "<noscript>" + ends + text,
            String(repeating: "<title-x>", count: 600) + text,
            fonts + text,
            String(repeating: "<table><td>", count: 600) + text,
            String(repeating: "<o:p><q>", count: 300) + text,
        ]
    }()

    @Test("HTML with more elements open than SwiftSoup takes loses its innermost containers, not its text", arguments: pastTheLimit)
    func pastTheParsersLimit(html: String) throws {
        #expect(throws: (any Error).self) { try SwiftSoup.parse(html) }
        for document in [try HTMLParser.parse(html), try HTMLParser.parseFragment(html)] {
            let text = try document.body()?.text()
            #expect(text == "x one two 1 < 2 <3")
        }
    }
}
