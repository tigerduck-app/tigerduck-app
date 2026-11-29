import Foundation
import Testing
@testable import TigerDuck

/// One sign-in on the device, over a made-up backend: the pairing to judge, one decision sent once,
/// every way it can end, the countdown, and who may approve at all.
@MainActor
struct WebLoginModelTests {
    private nonisolated static let code = "aB3_-xYz09QwErTyUiOpAsDfGhJkLzXcVbNm1234567"
    private nonisolated static let link = "https://share.tigerduck.app/WEBLOGIN#\(code)"
    private let pairing = WebPairing.test()
    private let pairings = FakePairings(answer: .test())
    private let time = ManualWebLoginClock()

    private func model(
        access: WebLoginAccess = .signedIn(testSignIn), opened: String? = WebLoginModelTests.link
    ) async throws -> WebLoginModel {
        let model = WebLoginModel(pairings: pairings, access: access, link: opened.flatMap(WebLoginLink.init), clock: time.clock)
        try await waitUntil { model.step != .loading || pairings.calls.count > 0 }
        await Task.yield()
        return model
    }

    private func settled(_ model: WebLoginModel) async throws {
        try await waitUntil { model.step != .loading && model.step.asking?.sending == nil }
    }

    private func asking(_ secondsLeft: Int? = 120, sending: WebLoginDecision? = nil, failure: WebLoginFailure? = nil) -> WebLoginStep {
        .asking(WebLoginAsking(pairing: pairing, secondsLeft: secondsLeft, sending: sending, failure: failure))
    }

    @Test("a link inspects what is signing in, then approving signs it in")
    func approves() async throws {
        let model = try await model()
        try await settled(model)
        #expect(model.step == asking())

        model.approve()
        try await settled(model)

        #expect(model.step == .approved)
        #expect(pairings.calls == ["inspect", "approve"])
    }

    @Test("denying refuses it")
    func denies() async throws {
        let model = try await model()
        try await settled(model)
        model.deny()
        try await settled(model)

        #expect(model.step == .denied)
        #expect(pairings.calls == ["inspect", "deny"])
    }

    @Test("the page waits while the inspection is out")
    func loading() async throws {
        let held = HeldAnswer<WebPairing>()
        pairings.inspect = { _ in try await held.value() }
        let model = try await model()
        #expect(model.step == .loading)

        held.send(pairing)
        try await settled(model)
        #expect(model.step == asking())
    }

    @Test("each of the pairing's ends has its own page, on the inspection or on a decision", arguments: [
        ("pairing_expired", WebLoginEnd.expired), ("pairing_used", .used), ("pairing_cancelled", .cancelled),
        ("pairing_denied", .denied), ("pairing_not_found", .notFound),
    ])
    func ends(code: String, end: WebLoginEnd) async throws {
        let refusal = WebPairingError.refused(status: code == "pairing_not_found" ? 404 : 409, code: code)
        pairings.inspect = { _ in throw refusal }
        let inspected = try await model()
        try await settled(inspected)
        #expect(inspected.step == .ended(end))

        pairings.inspect = { [pairing] _ in pairing }
        pairings.approve = { _ in throw refusal }
        let decided = try await model()
        try await settled(decided)
        decided.approve()
        try await settled(decided)
        #expect(decided.step == .ended(end))
    }

    @Test("a failed inspection says why, and Try again asks again", arguments: [
        (WebPairingError.refused(status: 429, code: "rate_limited"), WebLoginFailure.rateLimited),
        (.unreachable, .noNetwork),
        (.refused(status: 500, code: "internal_error"), .other),
        (.refused(status: 422, code: "invalid_request"), .other),
        (.refused(status: 400, code: "device_id_required"), .other),
        (.unreadable, .other),
    ])
    func failures(thrown: WebPairingError, failure: WebLoginFailure) async throws {
        pairings.inspect = { _ in throw thrown }
        let model = try await model()
        try await settled(model)
        #expect(model.step == .failed(failure))

        pairings.inspect = { [pairing] _ in pairing }
        model.retry()
        try await settled(model)
        #expect(model.step == asking())
        #expect(pairings.calls == ["inspect", "inspect"])
    }

    @Test("a decision that got no answer brings both buttons back, with why")
    func decisionFailure() async throws {
        pairings.approve = { _ in throw WebPairingError.unreachable }
        let model = try await model()
        try await settled(model)
        model.approve()
        try await settled(model)
        #expect(model.step == asking(failure: .noNetwork))

        pairings.approve = { [pairing] _ in pairing }
        model.approve()
        try await settled(model)
        #expect(model.step == .approved)
        #expect(pairings.calls == ["inspect", "approve", "approve"])
    }

    @Test("a double tap sends one decision, and the other button sends none while it is out")
    func doubleTap() async throws {
        let held = HeldAnswer<WebPairing>()
        pairings.approve = { _ in try await held.value() }
        let model = try await model()
        try await settled(model)

        model.approve()
        model.approve()
        try await waitUntil { held.isWaiting }
        model.deny()
        model.approve()
        #expect(model.step == asking(sending: .approve))

        held.send(pairing)
        try await settled(model)
        #expect(model.step == .approved)
        #expect(pairings.calls == ["inspect", "approve"])
    }

    @Test("the countdown runs to expires_in, then the page expires with no call")
    func countdown() async throws {
        pairings.inspect = { _ in .test(expiresIn: 5) }
        let model = try await model()
        try await settled(model)
        #expect(model.step.asking?.secondsLeft == 5)

        try await waitUntil { time.sleeping == 1 }
        time.advance(by: .seconds(1))
        try await waitUntil { model.step.asking?.secondsLeft == 4 }

        for _ in 0..<4 {
            try await waitUntil { time.sleeping == 1 }
            time.advance(by: .seconds(1))
        }
        try await waitUntil { model.step == .ended(.expired) }
        #expect(pairings.calls == ["inspect"])

        model.approve()
        await Task.yield()
        #expect(pairings.calls == ["inspect"])
    }

    @Test("without expires_in the countdown runs to expires_at, by the wall clock")
    func countdownToExpiresAt() async throws {
        pairings.inspect = { _ in .test(expiresIn: nil, expiresAt: Date(timeIntervalSince1970: 1_795_939_200 + 90)) }
        let model = try await model()
        try await settled(model)
        #expect(model.step.asking?.secondsLeft == 90)
    }

    @Test("a decision out at zero is the backend's to judge")
    func decisionAtZero() async throws {
        let held = HeldAnswer<WebPairing>()
        pairings.inspect = { _ in .test(expiresIn: 2) }
        pairings.approve = { _ in try await held.value() }
        let model = try await model()
        try await settled(model)
        model.approve()
        try await waitUntil { held.isWaiting && time.sleeping == 1 }
        time.advance(by: .seconds(3))
        try await waitUntil { model.step.asking?.secondsLeft == 0 }
        #expect(model.step.asking?.sending == .approve)

        held.send(pairing)
        try await settled(model)
        #expect(model.step == .approved)
    }

    @Test("not signed in, the page says so and sends nothing, from a link or the scanner")
    func notSignedIn() async throws {
        #expect(try await model(access: .notSignedIn).step == .notSignedIn)
        #expect(try await model(access: .notSignedIn, opened: nil).step == .notSignedIn)
        #expect(pairings.calls.isEmpty)
    }

    @Test("a session that ended or that the backend refused is not signed in either")
    func refusedSession() async throws {
        pairings.inspect = { _ in throw WebPairingError.notSignedIn }
        let inspected = try await model()
        try await settled(inspected)
        #expect(inspected.step == .notSignedIn)

        pairings.inspect = { [pairing] _ in pairing }
        pairings.approve = { _ in throw WebPairingError.notSignedIn }
        let decided = try await model()
        try await settled(decided)
        decided.approve()
        try await settled(decided)
        #expect(decided.step == .notSignedIn)
    }

    @Test("the demo cannot approve, and sends nothing")
    func demo() async throws {
        let model = try await model(access: .demo)
        #expect(model.step == .demo)
        model.approve()
        model.retry()
        #expect(pairings.calls.isEmpty)
    }

    @Test("a link with no code is an invalid code, and sends nothing")
    func invalidLink() async throws {
        #expect(try await model(opened: "https://share.tigerduck.app/WEBLOGIN").step == .ended(.invalidCode))
        #expect(try await model(opened: "https://share.tigerduck.app/WEBLOGIN#").step == .ended(.invalidCode))
        #expect(pairings.calls.isEmpty)
    }

    @Test("the scanner takes a sign-in code, and says a class table code is none")
    func scanner() async throws {
        let model = try await model(opened: nil)
        #expect(model.step == .scanning)

        #expect(!model.scanned("https://example.com"))
        #expect(model.scanned("HTTPS://SHARE.TIGERDUCK.APP/CLASSTABLE/1ABCDEF"))
        #expect(model.notice == .notWebLogin)
        // Nothing else is taken while the notice is up.
        #expect(!model.scanned(Self.link))
        #expect(pairings.calls.isEmpty)

        model.dismissNotice()
        #expect(model.scanned(Self.link))
        try await settled(model)
        #expect(model.step == asking())
        #expect(pairings.calls == ["inspect"])
        #expect(!model.scanned(Self.link))
    }

    @Test("the scanner says a sign-in link with no code is invalid")
    func scannerInvalid() async throws {
        let model = try await model(opened: nil)
        #expect(model.scanned("https://share.tigerduck.app/WEBLOGIN"))
        #expect(model.notice == .invalidCode)
        #expect(pairings.calls.isEmpty)
    }

    @Test("an end reached from the scanner can scan again, and one from a link cannot")
    func scanAgain() async throws {
        pairings.inspect = { _ in throw WebPairingError.refused(status: 404, code: "pairing_not_found") }
        let scanned = try await model(opened: nil)
        #expect(scanned.scanned(Self.link))
        try await settled(scanned)
        #expect(scanned.step == .ended(.notFound))
        scanned.scanAgain()
        #expect(scanned.step == .scanning)

        let linked = try await model()
        try await settled(linked)
        linked.scanAgain()
        #expect(linked.step == .ended(.notFound))
    }

    @Test("a page closed with a call out shows nothing of its answer")
    func closed() async throws {
        let held = HeldAnswer<WebPairing>()
        pairings.approve = { _ in try await held.value() }
        let model = try await model()
        try await settled(model)
        model.approve()
        try await waitUntil { held.isWaiting }
        model.close()
        held.send(pairing)
        for _ in 0..<10 { await Task.yield() }
        #expect(model.step.asking?.sending == .approve)
    }

    @Test("a sign-out while the inspection is out shows no pairing, and sends no decision")
    func signedOutWhileInspecting() async throws {
        let account = TestSignIn()
        let held = HeldAnswer<WebPairing>()
        pairings.inspect = { _ in try await held.value() }
        let model = try await model(access: .signedIn(account.signIn))
        try await waitUntil { held.isWaiting }

        account.signOut()
        held.send(pairing)
        try await waitUntil { model.step == .notSignedIn }
        model.approve()
        #expect(pairings.calls == ["inspect"])
    }

    @Test("a sign-out or account switch with the number shown sends no decision, as any other account")
    func signedOutBeforeDeciding() async throws {
        let account = TestSignIn()
        let model = try await model(access: .signedIn(account.signIn))
        try await settled(model)
        #expect(model.step == asking())

        account.signOut()
        model.approve()
        #expect(model.step == .notSignedIn)
        #expect(pairings.calls == ["inspect"])
        #expect(pairings.signIns.allSatisfy { $0 == account.signIn })
    }

    @Test("a sign-out while the decision is out shows the sign-out, not the approval")
    func signedOutWhileDeciding() async throws {
        let account = TestSignIn()
        let held = HeldAnswer<WebPairing>()
        pairings.approve = { _ in try await held.value() }
        let model = try await model(access: .signedIn(account.signIn))
        try await settled(model)
        model.approve()
        try await waitUntil { held.isWaiting }

        account.signOut()
        held.send(pairing)
        try await waitUntil { model.step == .notSignedIn }
    }

    @Test("the code is not in the page's state, nor in what a failure leaves there")
    func codeNotInState() async throws {
        pairings.inspect = { _ in throw WebPairingError.refused(status: 500, code: "internal_error") }
        let model = try await model()
        try await settled(model)
        var dumped = ""
        dump(model, to: &dumped)
        for printed in [String(describing: model.step), dumped] {
            #expect(!printed.contains(Self.code))
        }
    }
}
