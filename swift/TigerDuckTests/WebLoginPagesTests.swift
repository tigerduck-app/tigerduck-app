import Foundation
import Testing
@testable import TigerDuck

/// Who the page approves for, read as it opens, and what a request does to the page on screen. A
/// made-up client answers each code with its own number.
@MainActor
struct WebLoginPagesTests {
    private static let codeA = String(repeating: "A", count: 43)
    private static let codeB = String(repeating: "B", count: 43)
    private let linkA = WebLoginLink("https://share.tigerduck.app/WEBLOGIN#\(codeA)")!
    private let linkB = WebLoginLink("https://share.tigerduck.app/WEBLOGIN#\(codeB)")!
    private let pairings = FakePairings(answer: .test())
    private let account = TestSignIn()

    init() {
        pairings.name = { $0.value == Self.codeA ? "A" : "B" }
        pairings.inspect = { .test(number: $0 == "A" ? "1111" : "2222") }
    }

    private func pages(signedIn: @escaping () -> Bool = { true }) -> WebLoginPages {
        WebLoginPages { [pairings, account] request in
            let access = WebLoginAccess(signIn: account.signIn, signedIn: signedIn())
            switch request {
            case .link(let link): return WebLoginModel(pairings: pairings, access: access, link: link)
            case .scan: return WebLoginModel(pairings: pairings, access: access, link: nil)
            default: return nil
            }
        }
    }

    private func number(on pages: WebLoginPages) -> String? {
        pages.shown?.step.asking?.pairing.confirmationNumber
    }

    @Test("signed out, a link opens the page that says so")
    func signedOut() {
        let pages = pages(signedIn: { false })
        pages.open(.link(linkA))
        #expect(pages.shown?.step == .notSignedIn)
        #expect(pairings.calls.isEmpty)
    }

    @Test("the demo, signed in as it is, cannot approve; a sign-out of the demo is a sign-out")
    func demo() {
        let series = AccountSession(signIns: SignInSeries())
        let demo = series.startDemoSignIn()
        #expect(WebLoginAccess(signIn: demo, signedIn: true) == .demo)
        let after = series.endSignIn()
        #expect(WebLoginAccess(signIn: after, signedIn: false) == .notSignedIn)
        #expect(WebLoginAccess(signIn: demo, signedIn: false) == .demo)
        #expect(WebLoginAccess(signIn: endedTestSignIn, signedIn: true) == .notSignedIn)
        #expect(WebLoginAccess(signIn: testSignIn, signedIn: true) == .signedIn(testSignIn))
    }

    @Test("a link while a pairing is on screen waits, and the decision goes to the pairing shown")
    func newerLinkWaits() async throws {
        let pages = pages()
        pages.open(.link(linkA))
        let first = try #require(pages.shown)
        try await waitUntil { number(on: pages) == "1111" }

        pages.open(.link(linkB))
        #expect(pages.shown === first)
        #expect(first.newerWaiting)
        #expect(number(on: pages) == "1111")
        first.approve()
        try await waitUntil { first.step == .approved }
        #expect(pairings.calls == ["inspect A", "approve A"])

        pages.end()
        try await waitUntil { number(on: pages) == "2222" }
        #expect(pairings.calls == ["inspect A", "approve A", "inspect B"])
    }

    @Test("a link while a decision is out waits for it, and the decision lands on its own pairing")
    func newerLinkWhileDeciding() async throws {
        let held = HeldAnswer<WebPairing>()
        pairings.approve = { _ in try await held.value() }
        let pages = pages()
        pages.open(.link(linkA))
        let first = try #require(pages.shown)
        try await waitUntil { number(on: pages) == "1111" }
        first.approve()
        try await waitUntil { held.isWaiting }

        pages.open(.link(linkB))
        #expect(pages.shown === first)
        held.send(.test(number: "1111"))
        try await waitUntil { first.step == .approved }
        #expect(pairings.calls == ["inspect A", "approve A"])

        pages.end()
        try await waitUntil { number(on: pages) == "2222" }
    }

    @Test("the same link again, while its page checks it or shows it, is that page and opens nothing more")
    func sameLinkAgain() async throws {
        let held = HeldAnswer<Void>()
        pairings.inspect = { name in
            try await held.value()
            return .test(number: name == "A" ? "1111" : "2222")
        }
        let pages = pages()
        pages.open(.link(linkA))
        let page = try #require(pages.shown)
        #expect(page.step == .loading)

        pages.open(.link(WebLoginLink("https://share.tigerduck.app/WEBLOGIN#\(Self.codeA)")!))
        held.send(())
        try await waitUntil { number(on: pages) == "1111" }
        pages.open(.link(linkA))

        #expect(pages.shown === page)
        #expect(!page.newerWaiting)
        page.approve()
        try await waitUntil { page.step == .approved }

        pages.end()
        #expect(pages.shown == nil)
        #expect(pairings.calls == ["inspect A", "approve A"])
    }

    @Test("a request shown at once drops an older one that waited, so the newest wins")
    func newestWins() async throws {
        let pages = pages()
        pages.open(.link(linkA))
        try await waitUntil { number(on: pages) == "1111" }
        pages.open(.link(linkB))
        pages.shown?.approve()
        try await waitUntil { pages.shown?.step == .approved }

        // A's page holds no pairing now: the Settings scanner takes its place at once.
        pages.open(.scan)
        #expect(pages.shown?.step == .scanning)

        pages.end()
        #expect(pages.shown == nil)
        #expect(pairings.calls == ["inspect A", "approve A"])
    }

    @Test("a page with no pairing on it gives way to a link at once")
    func endedPageGivesWay() async throws {
        pairings.inspect = { name in
            if name == "A" { throw WebPairingError.refused(status: 409, code: "pairing_expired") }
            return .test(number: "2222")
        }
        let pages = pages()
        pages.open(.link(linkA))
        try await waitUntil { pages.shown?.step == .ended(.expired) }

        pages.open(.link(linkB))
        try await waitUntil { number(on: pages) == "2222" }
    }

    @Test("a newer request takes the place of the page on screen, and ending it closes the page")
    func replaces() {
        let pages = pages(signedIn: { false })
        pages.open(.link(linkA))
        let first = pages.shown
        pages.open(.scan)
        #expect(first !== pages.shown)
        pages.end()
        #expect(pages.shown == nil)
    }

    @Test("requests wait for the host in memory, and a newer one replaces one not yet taken")
    func requests() {
        let requests = WebLoginRequests()
        #expect(requests.take() == nil)
        requests.open(linkA)
        requests.scan()
        #expect(requests.take() == .scan)
        #expect(requests.pending == nil)
    }
}
