import Foundation
import Testing
@testable import TigerDuckWatch_Watch_App

/// Serialized: the store keeps its credential in the Watch's Keychain, which every test shares.
@Suite("Watch library code", .serialized)
@MainActor
struct WatchLibraryCodeTests {
    private static let code = "https://example.invalid/demo-library-code"

    private static func credential(epoch: Int, username: String = "B11000000", code: String?) -> WatchLibraryCredentialPayload {
        WatchLibraryCredentialPayload(
            kind: .set, credEpoch: epoch, issuedAtMs: Int64(Date().timeIntervalSince1970 * 1000),
            username: username, password: "password", code: code
        )
    }

    private static func waitForAnswer(_ model: LibraryQRViewModel) async throws {
        for _ in 0..<600 where model.qrImage == nil && model.error == nil {
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    /// The test host's phone is never reachable and its library requests fail at `SchoolNetworkGuard`,
    /// so a code shown with no error came from the store.
    @Test("a credential sent with a code shows that code without asking the phone or the library")
    func theCodeShowsWithNoRequest() async throws {
        try #require(SchoolNetworkGuard.isInstalled)
        LibraryQRCache.shared.clear()
        let suiteName = "WatchLibraryCodeTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = WatchLibraryCredentialsStore(defaults: defaults)
        store._resetForTests()
        defer {
            store._resetForTests()
            LibraryQRCache.shared.clear()
        }

        #expect(store.apply(Self.credential(epoch: 1, code: Self.code)) == .applied)
        #expect(store.fixedCode() == Self.code)
        let model = LibraryQRViewModel(store: store)
        model.onAppear()
        defer { model.onDisappear() }
        try await Self.waitForAnswer(model)

        #expect(model.error == nil)
        #expect(model.qrImage != nil)
        #expect(LibraryQRCache.shared.reusable() == Self.code)
    }

    @Test("a sign-in with no token back keeps the next one back for five minutes, and a new password does not wait",
          arguments: [URLError.Code.timedOut, .cannotDecodeRawData, .cannotDecodeContentData, .notConnectedToInternet])
    func aFailedSignInKeepsTheNextBack(code: URLError.Code) async throws {
        let store = WatchLibraryCredentialsStore.shared
        store._resetForTests()
        defer {
            store._resetForTests()
            WatchLibraryService.unansweredPost = nil
        }
        var posts = 0
        let send: WatchLibraryService.Send = { _, _ in
            posts += 1
            throw URLError(code)
        }
        #expect(store.apply(Self.credential(epoch: 1, code: nil)) == .applied)
        for _ in 0..<2 {
            await #expect(throws: URLError.self) { try await WatchLibraryService.ensureToken(send: send) }
        }
        let wasSent = code != .notConnectedToInternet
        #expect(posts == (wasSent ? 1 : 2))
        guard wasSent else { return }

        WatchLibraryService.unansweredPost?.account[0] = "B11000001"
        await #expect(throws: URLError.self) { try await WatchLibraryService.ensureToken(send: send) }
        #expect(posts == 2)
        WatchLibraryService.unansweredPost?.at -= CredentialPost.unansweredPause
        await #expect(throws: URLError.self) { try await WatchLibraryService.ensureToken(send: send) }
        #expect(posts == 3)
    }

    @Test("two requests for the code at once post the password once")
    func requestsAtOnceShareOneSignIn() async throws {
        let store = WatchLibraryCredentialsStore.shared
        store._resetForTests()
        defer {
            store._resetForTests()
            WatchLibraryService.unansweredPost = nil
        }
        #expect(store.apply(Self.credential(epoch: 1, code: nil)) == .applied)
        var posts = 0
        let send: WatchLibraryService.Send = { _, _ in
            posts += 1
            try await Task.sleep(for: .milliseconds(100))
            throw URLError(.timedOut)
        }
        async let first = try? WatchLibraryService.ensureToken(send: send)
        async let second = try? WatchLibraryService.ensureToken(send: send)
        #expect(await [first, second] == [nil, nil])
        #expect(posts == 1)
    }

    @Test("a sign-in that answers after another account arrived leaves no token behind, and the new one signs in")
    func aLateAnswerKeepsNoTokenOfTheEarlierAccount() async throws {
        let store = WatchLibraryCredentialsStore.shared
        store._resetForTests()
        defer { store._resetForTests() }
        #expect(store.apply(Self.credential(epoch: 1, code: nil)) == .applied)
        var posts = 0
        let send: WatchLibraryService.Send = { request, _ in
            posts += 1
            if posts == 1 { #expect(store.apply(Self.credential(epoch: 2, username: "B11000001", code: nil)) == .applied) }
            let expiry = Int64(Date().addingTimeInterval(86_400).timeIntervalSince1970 * 1000)
            let body = #"{"data": {"username": "", "token": "token-\#(posts)", "expirationTimeStamp": \#(expiry)}}"#
            let url = try #require(request.url)
            return (Data(body.utf8), try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)))
        }

        #expect(try await WatchLibraryService.ensureToken(send: send) == "token-2")
        #expect(store.loadToken()?.0 == "token-2")
    }

    @Test("the Watch asks the library itself unless the phone did and it holds no token", arguments: [
        (WatchLibraryServiceError.phoneAskedInVain, false, false), (.phoneAskedInVain, true, true),
        (.qrGenerationFailed("locked"), false, true), (.networkError(URLError(.timedOut)), false, true),
    ])
    func whoAsksTheLibrary(phoneError: WatchLibraryServiceError, tokenIsValid: Bool, asksItself: Bool) async {
        var asked = false
        let code = try? await LibraryQRViewModel.fetchCode(
            asksPhone: true, fromPhone: { throw phoneError },
            tokenIsValid: { tokenIsValid },
            fromLibrary: {
                asked = true
                return "code"
            }
        )
        #expect(asked == asksItself)
        #expect(code?.payload == (asksItself ? "code" : nil))
    }

    @Test("after the phone asked in vain the Watch posts no password either, also once the phone is out of reach")
    func thePhonesPauseIsKept() async throws {
        let store = WatchLibraryCredentialsStore.shared
        store._resetForTests()
        defer {
            store._resetForTests()
            WatchLibraryService.unansweredPost = nil
        }
        #expect(store.apply(Self.credential(epoch: 1, code: nil)) == .applied)
        _ = try? await LibraryQRViewModel.fetchCode(
            asksPhone: true, fromPhone: { throw WatchLibraryServiceError.phoneAskedInVain }, tokenIsValid: { false },
            fromLibrary: { "code" }
        )
        let began = WatchLibraryService.unansweredPost?.at
        WatchLibraryService.startPause(WatchLibraryServiceError.phoneAskedInVain, for: WatchLibraryService.storedAccount)
        #expect(began != nil && WatchLibraryService.unansweredPost?.at == began)
        var posts = 0
        await #expect(throws: WatchLibraryServiceError.self) {
            try await WatchLibraryService.ensureToken { _, _ in
                posts += 1
                throw URLError(.timedOut)
            }
        }
        #expect(posts == 0)
    }

    @Test("the code of the account before is gone once another one is sent")
    func anotherAccountClearsTheCode() async throws {
        let defaults = UserDefaults.standard, store = WatchLibraryCredentialsStore(defaults: defaults)
        store._resetForTests()
        defer {
            store._resetForTests()
            LibraryQRCache.shared.clear()
        }
        #expect(store.apply(Self.credential(epoch: 1, code: Self.code)) == .applied)
        let model = LibraryQRViewModel(store: store)
        model.onAppear()
        defer { model.onDisappear() }
        try await Self.waitForAnswer(model)
        try #require(model.qrImage != nil)
        #expect(store.apply(Self.credential(epoch: 2, username: "B11000001", code: nil)) == .applied)
        for _ in 0..<100 where model.username != "B11000001" { try await Task.sleep(for: .milliseconds(100)) }
        #expect(model.username == "B11000001")
        #expect(model.qrImage == nil)
        #expect(LibraryQRCache.shared.reusable() == nil)
    }

    @Test("an answer to a request made before the account changed or signed out is dropped, a failure too", arguments: [
        (nil, false), ("B11000001", false), ("B11000001", true),
    ] as [(String?, Bool)])
    func aLateAnswerIsDropped(nextUsername: String?, fails: Bool) async throws {
        let store = WatchLibraryCredentialsStore.shared
        store._resetForTests()
        defer { store._resetForTests() }
        #expect(store.apply(Self.credential(epoch: 1, code: nil)) == .applied)
        await #expect(throws: CancellationError.self) {
            try await LibraryQRViewModel.fetchCode(
                asksPhone: false, fromPhone: { ("phone", 30) }, tokenIsValid: { true },
                fromLibrary: {
                    store._resetForTests()
                    if let nextUsername { _ = store.apply(Self.credential(epoch: 2, username: nextUsername, code: nil)) }
                    if fails { throw URLError(.timedOut) }
                    return "code"
                }
            )
        }
    }

    @Test("a failure of the account before pauses neither the new account nor ends its pause")
    func anEarlierAccountsFailurePausesNothing() async throws {
        let store = WatchLibraryCredentialsStore.shared
        store._resetForTests()
        defer {
            store._resetForTests()
            WatchLibraryService.unansweredPost = nil
        }
        #expect(store.apply(Self.credential(epoch: 1, code: nil)) == .applied)
        _ = try? await LibraryQRViewModel.fetchCode(
            asksPhone: true,
            fromPhone: {
                #expect(store.apply(Self.credential(epoch: 2, username: "B11000001", code: nil)) == .applied)
                throw WatchLibraryServiceError.phoneAskedInVain
            },
            tokenIsValid: { false }, fromLibrary: { "code" }
        )
        #expect(WatchLibraryService.unansweredPost == nil)

        let current = try #require(WatchLibraryService.storedAccount)
        WatchLibraryService.startPause(URLError(.timedOut), for: current)
        WatchLibraryService.startPause(URLError(.timedOut), for: ["B00000000", "earlier"])
        #expect(WatchLibraryService.unansweredPost?.account == current)
    }

    @Test("a credential without a code, and a wipe, drop the code an earlier one came with")
    func aLaterCredentialDropsTheCode() throws {
        let suiteName = "WatchLibraryCodeTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = WatchLibraryCredentialsStore(defaults: defaults)
        store._resetForTests()
        defer { store._resetForTests() }

        #expect(store.apply(Self.credential(epoch: 1, code: Self.code)) == .applied)
        #expect(store.apply(Self.credential(epoch: 2, code: nil)) == .applied)
        #expect(store.fixedCode() == nil)

        #expect(store.apply(Self.credential(epoch: 3, code: Self.code)) == .applied)
        let wipe = WatchLibraryCredentialPayload(
            kind: .wipe, credEpoch: 4, issuedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        #expect(store.apply(wipe) == .applied)
        #expect(store.fixedCode() == nil)
    }
}
