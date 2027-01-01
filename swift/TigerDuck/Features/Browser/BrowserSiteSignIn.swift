import Defaults
import WebKit

/// Signs the browser in to a school site with a password of its own, or fills its sign-in form,
/// on each page the browser finishes loading. The values go to the page as arguments, and only
/// into the main frame at an address `BrowserSchoolSites` lists, which the script checks again as
/// it uses them.
@MainActor
struct BrowserSiteSignIn {
    struct Account {
        let studentId: String
        let password: String
    }

    var account: () -> Account?
    /// Whether the app's school session is live, renewed where it lapsed, so the stored password
    /// is one the school takes.
    var sessionIsLive: () async -> Bool = { false }
    /// Runs a post of the stored password the site makes itself, which answers its HTTP status,
    /// under the app's rules for automatic posts; nil when the rules hold it back.
    var postingStoredPassword: @MainActor (_ post: @MainActor () async -> Int?) async -> Int? = { await $0() }
    /// Whether the sign-in this runs for, and the browser store it started in, are still current.
    var isCurrent: () -> Bool = { true }

    func pageFinished(in webView: WKWebView) async {
        guard let url = webView.url, let page = BrowserSchoolSites.page(of: url) else { return }
        if page.origin + page.path == BrowserSchoolSites.tokenSignInPage {
            return await signInWithToken(in: webView, at: ["origin": page.origin, "path": page.path])
        }
        guard let form = BrowserSchoolSites.signInForm(at: url), let account = account() else { return }
        var arguments: [String: Any] = [
            "origin": page.origin, "path": page.path, "studentIdField": form.studentId, "studentId": account.studentId,
            "passwordField": NSNull(), "password": NSNull(),
        ]
        if let passwordField = form.password {
            arguments["passwordField"] = passwordField
            arguments["password"] = account.password
        }
        await run(Self.fill, arguments, in: webView, world: .defaultClient)
    }

    /// The credit program system: a token it still takes is kept; else the stored password is
    /// posted as its popup posts it, and the popup opens for the student when that does not sign in.
    private func signInWithToken(in webView: WKWebView, at page: [String: Any]) async {
        let state = await run(Self.savedToken, page, in: webView, world: .defaultClient) as? String
        guard state == "signedOut" || state == "posted" else { return }
        if state == "signedOut", await sessionIsLive(), let account = account() {
            let arguments = page.merging(["studentId": account.studentId, "password": account.password]) { $1 }
            var answer: Any?
            let status = await postingStoredPassword {
                answer = await run(Self.postToken, arguments, in: webView, world: .defaultClient)
                return (answer as? [String: Any])?["status"] as? Int
            }
            if answer as? String == Self.postedBefore { return }
            if let status, (200..<300).contains(status), let token = (answer as? [String: Any])?["token"] as? String {
                guard isCurrent() else { return }
                await run(Self.keepToken, page.merging(["token": token]) { $1 }, in: webView, world: .defaultClient)
                return
            }
        }
        await run(Self.openPopup, page, in: webView, world: .page)
    }

    @discardableResult
    private func run(_ script: String, _ arguments: [String: Any], in webView: WKWebView, world: WKContentWorld) async -> Any? {
        do {
            return try await webView.callAsyncJavaScript(script, arguments: arguments, in: nil, contentWorld: world)
        } catch {
            AppLogger.breadcrumb("a school site's sign-in script did not finish", category: "browser")
            return nil
        }
    }

    /// Fills only empty fields, as the student may have typed, and leaves every other field alone:
    /// nothing unless the fields share one form that posts to the page's own origin, and the
    /// password only beside the stored student id, never beside one the student typed.
    nonisolated static let fill = """
    const field = (name) => Array.prototype.find.call(
      document.getElementsByName(name), (element) => element instanceof HTMLInputElement && element.form !== null);
    const formAction = Object.getOwnPropertyDescriptor(HTMLFormElement.prototype, 'action').get;
    const controlAction = (element) => Object.getOwnPropertyDescriptor(
      element instanceof HTMLButtonElement ? HTMLButtonElement.prototype : HTMLInputElement.prototype, 'formAction').get;
    const checked = (before) => {
      if (location.origin !== origin || location.pathname !== path) return null;
      const id = field(studentIdField), secret = passwordField === null ? null : field(passwordField);
      if (!id || (passwordField !== null && (!secret || secret.type !== 'password' || secret.form !== id.form))) return null;
      const own = (getter, element) => new URL(getter.call(element)).origin === origin;
      if (!own(formAction, id.form)) return null;
      const controls = Document.prototype.querySelectorAll.call(document, 'button, input');
      if (Array.prototype.some.call(controls, (element) => element.form === id.form && !own(controlAction(element), element))) return null;
      if (before && (id !== before.id || secret !== before.secret || id.form !== before.form || id.value !== studentId)) return null;
      return { id, secret, form: id.form };
    };
    const fill = (element, value) => {
      element.value = value;
      element.dispatchEvent(new Event('input', { bubbles: true }));
      element.dispatchEvent(new Event('change', { bubbles: true }));
    };
    const before = checked(null);
    if (!before) return false;
    const { id, secret } = before;
    const withPassword = secret && (!id.value || id.value === studentId);
    if (!id.value) fill(id, studentId);
    if (!withPassword) return true;
    if (!checked(before)) return false;
    if (!secret.value) fill(secret, password);
    return true;
    """

    /// The credit program system keeps the token its sign-in popup gets from `api/tokens` in a
    /// `token` cookie, which its pages send to `api/` as a bearer token.
    nonisolated static let savedToken = """
    if (location.origin !== origin || location.pathname !== path) return 'elsewhere';
    const saved = document.cookie.split('; ').find((cookie) => cookie.startsWith('token='));
    if (saved) {
      try {
        const users = await fetch('api/users', { headers: { Authorization: 'Bearer ' + decodeURIComponent(saved.slice(6)) } });
        if (users.ok) return 'signedIn';
        if (users.status === 429 || users.status >= 500) return 'unavailable';
      } catch (error) {
        if (!(error instanceof URIError)) return 'unavailable';
      }
    }
    try {
      return sessionStorage.getItem('tigerduck.tokenPosted') ? 'posted' : 'signedOut';
    } catch (error) {
      return 'posted';
    }
    """

    nonisolated static let postedBefore = "postedBefore"

    /// Answers the HTTP status, 0 when no answer came, and the token; `postedBefore` when this tab
    /// posted already, and null when nothing was posted. A 307 or 308 redirect would send the
    /// password on, so a redirect fails.
    nonisolated static let postToken = """
    if (location.origin !== origin || location.pathname !== path) return null;
    try {
      if (sessionStorage.getItem('tigerduck.tokenPosted')) return 'postedBefore';
      sessionStorage.setItem('tigerduck.tokenPosted', '1');
    } catch (error) {
      return null;
    }
    let answer;
    try {
      answer = await fetch('api/tokens', {
        method: 'post', redirect: 'error', body: JSON.stringify({ AccountId: studentId, Password: password }),
        headers: { 'Content-Type': 'application/json; charset=utf-8' }, signal: AbortSignal.timeout(15000),
      });
    } catch (error) {
      return navigator.onLine ? { status: 0 } : null;
    }
    if (!answer.ok) return { status: answer.status };
    const token = await answer.json().then((body) => body.Token, () => null);
    return { status: answer.status, token: typeof token === 'string' && token ? token : null };
    """

    /// Keeps the token as the site does, in a `token` cookie, and loads the page again with it.
    nonisolated static let keepToken = """
    if (location.origin !== origin || location.pathname !== path) return false;
    document.cookie = 'token=' + encodeURIComponent(token) + '; path=/; max-age=86400';
    location.reload();
    return true;
    """

    /// Run in the page's world, which holds the Vue app whose store opens the popup.
    nonisolated static let openPopup = """
    if (location.origin !== origin || location.pathname !== path) return false;
    const app = document.getElementById('app');
    const store = app && app.__vue__ && app.__vue__.$store;
    if (store) store.commit('setShowLogin', true);
    return !!store;
    """
}

extension BrowserSiteSignIn {
    init(auth: AuthService?, for signIn: SignIn) {
        self.init { [weak auth] in
            guard !signIn.isDemo, signIn.isCurrent, let studentId = auth?.storedStudentId, let password = auth?.storedPassword else {
                return nil
            }
            return Account(studentId: studentId, password: password)
        } sessionIsLive: { [weak auth] in
            guard !signIn.isDemo, signIn.isCurrent, let auth else { return false }
            return await auth.ensureAuthenticated(for: signIn)
        } postingStoredPassword: { post in
            await SchoolAccountSignIn.postStoredPassword(for: signIn, post)
        } isCurrent: { [resets = BrowserData.shared.storeResets] in
            signIn.isCurrent && BrowserData.shared.storeResets == resets
        }
    }

    /// What the browser loads to open `start` in the app's language: its site's sign-in link where
    /// it has one, without the cookies `BrowserSchoolSites.cookiesToDrop` names. A language cookie
    /// is deleted first, as setting one leaves a site's own `HttpOnly` cookie in place.
    static func opening(
        _ start: URL, for signIn: SignIn, in store: WKWebsiteDataStore,
        language: PortalLanguage = PortalLanguage(appLanguage: Defaults[.appLanguage])
    ) async -> URL {
        let resets = BrowserData.shared.storeResets
        let opening = signIn.isDemo ? start : BrowserSchoolSites.signInLink(for: start)
            ?? BrowserSchoolSites.page(start, in: language)
        let cookies = await store.httpCookieStore.allCookies()
        let dropped = BrowserSchoolSites.cookiesToDrop(from: cookies, opening: opening)
        for cookie in dropped + cookies.filter(BrowserSchoolSites.isLanguageCookie) {
            await store.httpCookieStore.deleteCookie(cookie)
        }
        for cookie in language == .en ? BrowserSchoolSites.englishCookies : [] {
            guard BrowserData.shared.storeResets == resets else { break }
            await store.httpCookieStore.setCookie(cookie)
        }
        return opening
    }
}
