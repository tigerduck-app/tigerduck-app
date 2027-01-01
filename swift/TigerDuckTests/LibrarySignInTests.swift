#if os(iOS)
import Defaults
import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct LibrarySignInTests {
    @MainActor
    private final class Calls {
        var count = 0
        var isOpen = false
        var callerIsCurrent = true
    }

    static var watchEpoch: Int {
        UserDefaults(suiteName: AppUserDefaults.appGroupIdentifier)?.integer(forKey: "watchLibraryCredEpoch") ?? 0
    }

    static func answer() -> LibraryLoginData {
        let expiry = Date().addingTimeInterval(86_400).timeIntervalSince1970 * 1000
        return LibraryLoginData(username: "", token: "token", expirationTimeStamp: Int64(expiry))
    }

    static func withStoredAccount(
        username: String = "B1LIB" + UUID().uuidString.prefix(8),
        _ body: (MemoryKeychain) async throws -> Void
    ) async throws {
        try await withExclusiveRealDefaults {
            let saved = LibraryService.storedPasswordRefusals
            LibraryService.setStoredPasswordRefusals((0, nil), for: testSignIn)
            defer {
                LibraryService.cancelStoredPasswordRetry()
                LibraryPasswordRetry.unansweredPost = nil
                LibraryService.setStoredPasswordRefusals(saved, for: testSignIn)
            }
            let keychain = MemoryKeychain.locked()
            try keychain.setObject(Data(username.utf8), forKey: AppConstants.KeychainKeys.libraryUsername)
            try keychain.setObject(Data("password".utf8), forKey: AppConstants.KeychainKeys.libraryPassword)
            try await SecureStore.$sharedForTesting.withValue(keychain) { try await body(keychain) }
        }
    }

    private static func refusesAnswer(withStatus status: Int, body: String = "") -> Bool {
        let url = URL(string: "https://api.lib.ntust.edu.tw/v1/passport/login")!
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        do {
            _ = try LibraryRequests.loginAnswer(response, data: Data(body.utf8))
            return false
        } catch LibraryServiceError.loginFailed {
            return true
        } catch {
            return false
        }
    }

    @Test func aSignInWithTheStoredCredentialsIsAnnounced() async throws {
        let calls = Calls()
        try await Self.withStoredAccount { _ in
            let observer = NotificationCenter.default.addObserver(
                forName: LibraryService.signInDidChange, object: nil, queue: nil
            ) { _ in MainActor.assumeIsolated { calls.count += 1 } }
            defer { NotificationCenter.default.removeObserver(observer) }
            _ = try await LibraryService.ensureToken { _, _ in Self.answer() }
            #expect(calls.count > 0)
        }
    }

    @Test func aRefusedPasswordWaitsAndARetryTheLibraryAcceptsEndsTheWait() async throws {
        let calls = Calls()
        let announcements = Calls()
        try await Self.withStoredAccount { _ in
            #expect(LibraryService.canSignInWithStoredCredentials)
            let epoch = Self.watchEpoch
            let observer = NotificationCenter.default.addObserver(
                forName: LibraryService.signInDidChange, object: nil, queue: nil
            ) { _ in MainActor.assumeIsolated { announcements.count += 1 } }
            defer { NotificationCenter.default.removeObserver(observer) }
            _ = try? await LibraryService.ensureToken { _, _ in
                calls.count += 1
                throw LibraryServiceError.loginFailed("wrong password")
            }
            #expect(announcements.count == 1)
            #expect(Defaults[.libraryStoredPasswordRefusals] == 1)
            #expect(!LibraryService.canSignInWithStoredCredentials)
            #expect(Self.watchEpoch == epoch + 1)
            #expect(LibraryService.storedPasswordIfAvailable() == nil)

            _ = try? await LibraryService.ensureToken { _, _ in
                calls.count += 1
                return Self.answer()
            }
            #expect(calls.count == 1)

            let firstWait = StoredPasswordLockoutBackoff.retryDelay(afterRefusals: 1)
            LibraryService.setStoredPasswordRefusals((1, Date().addingTimeInterval(-firstWait)), for: testSignIn)
            let token = try? await LibraryService.ensureToken { _, _ in
                calls.count += 1
                return Self.answer()
            }
            #expect(token == "token")
            #expect(calls.count == 2)
            #expect(LibraryService.storedPasswordRefusals.count == 0)
            #expect(LibraryService.canSignInWithStoredCredentials)
            #expect(Self.watchEpoch == epoch + 2)
            #expect(LibraryService.storedPasswordIfAvailable() == "password")
        }
    }

    @Test func afterTheQuickRetriesARefusalWaitsSixHours() async throws {
        let calls = Calls()
        try await Self.withStoredAccount { _ in
            let quickTries = StoredPasswordLockoutBackoff.quickRetries.count
            let lastQuickWait = StoredPasswordLockoutBackoff.retryDelay(afterRefusals: quickTries)
            LibraryService.setStoredPasswordRefusals((quickTries, Date().addingTimeInterval(-lastQuickWait)), for: testSignIn)
            _ = try? await LibraryService.ensureToken { _, _ in
                calls.count += 1
                throw LibraryServiceError.loginFailed("wrong password")
            }
            let refused = try #require(LibraryService.storedPasswordRefusals.last)
            #expect(LibraryService.storedPasswordRefusals.count == quickTries + 1)
            #expect(!LibraryService.storedPasswordPostIsDue(now: refused.addingTimeInterval(6 * 60 * 60 - 1)))
            #expect(LibraryService.storedPasswordPostIsDue(now: refused.addingTimeInterval(6 * 60 * 60)))

            _ = try? await LibraryService.ensureToken { _, _ in
                calls.count += 1
                return Self.answer()
            }
            #expect(calls.count == 1)
        }
    }

    @Test func aTypedSignInIsNotHeldBackAndEndsTheWait() async throws {
        let calls = Calls()
        try await Self.withStoredAccount { _ in
            let username = try #require(LibraryService.storedUsername)
            LibraryService.setStoredPasswordRefusals((4, Date()), for: testSignIn)
            try await LibraryService.login(username: username, password: "typed", request: { _, _ in
                calls.count += 1
                return Self.answer()
            })
            #expect(calls.count == 1)
            #expect(LibraryService.storedPasswordRefusals.count == 0)
            #expect(LibraryService.storedPasswordPostIsDue(now: Date()))
        }
    }

    @Test func aSignOutWhileARetryWaitsEndsTheWait() async throws {
        try await Self.withStoredAccount { _ in
            LibraryService.setStoredPasswordRefusals((1, Date()), for: testSignIn)
            LibraryService.signOutLibraryOnly()
            #expect(LibraryService.storedPasswordRefusals.count == 0)
            #expect(LibraryService.storedPasswordRefusals.last == nil)
        }
    }

    @Test func savedCredentialsEndTheRefusal() async throws {
        try await Self.withStoredAccount { _ in
            LibraryService.setStoredPasswordRefusals((2, Date()), for: testSignIn)
            LibraryService.saveCredentials(username: try #require(LibraryService.storedUsername), password: "new")
            #expect(LibraryService.canSignInWithStoredCredentials)
            #expect(LibraryService.storedPasswordPostIsDue(now: Date()))
        }
    }

    @Test func aFailedRequestTriesAgainNextTime() async throws {
        let calls = Calls()
        try await Self.withStoredAccount { _ in
            _ = try? await LibraryService.ensureToken { _, _ in
                calls.count += 1
                throw LibraryServiceError.networkError(URLError(.notConnectedToInternet))
            }
            #expect(LibraryService.canSignInWithStoredCredentials)

            let token = try? await LibraryService.ensureToken { _, _ in
                calls.count += 1
                return Self.answer()
            }
            #expect(token == "token")
            #expect(calls.count == 2)
        }
    }

    @Test func callersThatArriveTogetherShareOneSignIn() async throws {
        let calls = Calls()
        let signIn: @MainActor (String, String) async throws -> LibraryLoginData = { _, _ in
            calls.count += 1
            try await waitUntil { calls.isOpen }
            return Self.answer()
        }
        try await Self.withStoredAccount { _ in
            let first = Task { try await LibraryService.ensureToken(signIn: signIn) }
            let second = Task { try await LibraryService.ensureToken(signIn: signIn) }
            try await waitUntil { calls.count == 1 }
            calls.isOpen = true

            #expect(try await first.value == "token")
            #expect(try await second.value == "token")
            #expect(calls.count == 1)
        }
    }

    @Test func aSignOutDuringTheSignInKeepsNothing() async throws {
        let calls = Calls()
        try await Self.withStoredAccount { _ in
            let signingIn = Task {
                try await LibraryService.ensureToken { _, _ in
                    calls.count += 1
                    try await waitUntil { calls.isOpen }
                    return Self.answer()
                }
            }
            try await waitUntil { calls.count == 1 }
            LibraryService.signOutLibraryOnly()
            calls.isOpen = true

            await #expect(throws: LibraryServiceError.self) { try await signingIn.value }
            #expect(LibraryService.storedToken == nil)
            #expect(LibraryService.storedUsername == nil)
        }
    }

    @Test func aRefusalOfAReplacedPasswordIsNotKept() async throws {
        let calls = Calls()
        try await Self.withStoredAccount { keychain in
            let signingIn = Task {
                try await LibraryService.ensureToken { _, _ in
                    calls.count += 1
                    try await waitUntil { calls.isOpen }
                    throw LibraryServiceError.loginFailed("wrong password")
                }
            }
            try await waitUntil { calls.count == 1 }
            try keychain.setObject(Data("new".utf8), forKey: AppConstants.KeychainKeys.libraryPassword)
            calls.isOpen = true

            _ = try? await signingIn.value
            #expect(LibraryService.canSignInWithStoredCredentials)
        }
    }

    /// Control Center and the app switcher each count as a return to the app.
    @Test func aReturnSoonAfterAFailureSendsNothing() async throws {
        let calls = Calls()
        try await Self.withStoredAccount { _ in
            _ = try? await LibraryService.ensureToken { _, _ in
                throw LibraryServiceError.networkError(URLError(.timedOut))
            }
            let signedIn = await LibraryService.signInIfCredentialed { _, _ in
                calls.count += 1
                return Self.answer()
            }
            #expect(!signedIn)
            #expect(calls.count == 0)
        }
    }

    private static func answered(_ status: Int) -> any Error {
        let url = URL(string: "https://api.lib.ntust.edu.tw/v1/passport/login")!
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        do {
            _ = try LibraryRequests.loginAnswer(response, data: Data())
            return CancellationError()
        } catch {
            return error
        }
    }

    @Test(arguments: [403, 429, 503])
    func aPostTheLibraryDidNotAnswerKeepsTheNextOnesBack(status: Int) async throws {
        let calls = Calls()
        try await Self.withStoredAccount { _ in
            for _ in 0..<3 {
                await #expect(throws: LibraryServiceError.self) {
                    try await LibraryService.ensureToken { _, _ in
                        calls.count += 1
                        throw Self.answered(status)
                    }
                }
            }
            #expect(calls.count == 1)
            #expect(LibraryService.storedPasswordRefusals.count == 0)
            #expect(LibraryService.canSignInWithStoredCredentials)

            LibraryPasswordRetry.unansweredPost?.at -= CredentialPost.unansweredPause
            let token = try await LibraryService.ensureToken { _, _ in Self.answer() }
            #expect(token == "token")
        }
    }

    @Test(arguments: [(503, true), (429, false)])
    func aTryByHandPostsDuringThePauseUnlessTheLibraryAskedForFewerRequests(status: Int, posts: Bool) async throws {
        try await Self.withStoredAccount { _ in
            _ = try? await LibraryService.ensureToken { _, _ in throw Self.answered(status) }
            LibraryQRCache.shared.clear()
            let model = LibraryViewModel()
            defer { model.stopTimers() }
            model.backoffSchedule = [300]
            model.fetchCode = { try await LibraryService.ensureToken { _, _ in Self.answer() } }
            model.load()
            model.onAppear()
            try await waitUntil { model.isWaitingToRetry }

            model.retryNow()

            try await waitUntil { posts ? model.qrPayload == "token" : model.isWaitingToRetry }
            #expect(LibraryService.isTokenValid == posts)
        }
    }

    @Test func aSignOutDuringATypedSignInKeepsNothing() async throws {
        let calls = Calls()
        try await Self.withStoredAccount { _ in
            let signingIn = Task {
                try await LibraryService.login(username: "B1LIBTYPED", password: "typed", request: { _, _ in
                    calls.count += 1
                    try await waitUntil { calls.isOpen }
                    return Self.answer()
                })
            }
            try await waitUntil { calls.count == 1 }
            LibraryService.signOutLibraryOnly()
            calls.isOpen = true

            await #expect(throws: LibraryServiceError.self) { try await signingIn.value }
            #expect(LibraryService.storedUsername == nil)
            #expect(LibraryService.storedToken == nil)
        }
    }

    @Test func aSignInItsCallerNoLongerWantsKeepsNothing() async throws {
        let calls = Calls()
        try await Self.withStoredAccount { _ in
            let signingIn = Task {
                try await LibraryService.login(
                    username: "B1LIBSCHOOL",
                    password: "school",
                    stillCurrent: { calls.callerIsCurrent },
                    request: { _, _ in
                        calls.count += 1
                        try await waitUntil { calls.isOpen }
                        return Self.answer()
                    }
                )
            }
            try await waitUntil { calls.count == 1 }
            calls.callerIsCurrent = false
            calls.isOpen = true

            await #expect(throws: LibraryServiceError.self) { try await signingIn.value }
            #expect(LibraryService.storedUsername != "B1LIBSCHOOL")
            #expect(LibraryService.storedToken == nil)
        }
    }

    @Test func aSchoolSignOutKeepsTheLibraryAccount() async throws {
        let announcements = Calls()
        try await Self.withStoredAccount { keychain in
            let username = try #require(LibraryService.storedUsername)
            try keychain.setObject(Data(username.utf8), forKey: AppConstants.KeychainKeys.studentId)
            let observer = NotificationCenter.default.addObserver(
                forName: LibraryService.accountDidChange, object: nil, queue: nil
            ) { _ in MainActor.assumeIsolated { announcements.count += 1 } }
            defer { NotificationCenter.default.removeObserver(observer) }

            LibraryService.schoolAccountDidSignOut()

            #expect(LibraryService.storedUsername == username)
            #expect(LibraryService.canSignInWithStoredCredentials)
            #expect(announcements.count == 0)
        }
    }

    @Test func storedCredentialsCountAsSignedInOnceTheTokenRunsOut() async throws {
        try await Self.withStoredAccount { _ in
            #expect(!LibraryService.isTokenValid)
            #expect(LibraryService.hasAccount)
            LibraryService.setStoredPasswordRefusals((1, Date()), for: testSignIn)
            #expect(!LibraryService.hasAccount)
        }
        try await withExclusiveRealDefaults {
            try await SecureStore.$sharedForTesting.withValue(MemoryKeychain.locked()) {
                #expect(!LibraryService.hasAccount)
            }
        }
    }

    @Test func aFailedCodeRequestKeepsAStoredAccountSignedIn() async throws {
        try await Self.withStoredAccount { _ in
            LibraryQRCache.shared.clear()
            let model = LibraryViewModel()
            defer { model.stopTimers() }
            model.fetchCode = { throw URLError(.timedOut) }
            model.load()
            model.onAppear()
            try await waitUntil { model.errorMessage != nil }
            #expect(model.isLoggedIn)
        }
    }

    @Test func aRefusedCodeRequestSignsThePageOut() async throws {
        try await Self.withStoredAccount { _ in
            LibraryQRCache.shared.clear()
            let model = LibraryViewModel()
            defer { model.stopTimers() }
            model.fetchCode = {
                LibraryService.setStoredPasswordRefusals((1, Date()), for: testSignIn)
                throw LibraryServiceError.loginFailed("wrong password")
            }
            model.load()
            model.onAppear()
            try await waitUntil { !model.isLoggedIn }
        }
    }

    @Test func aRetryAfterAFailureKeepsRefreshingTheCode() async throws {
        try await Self.withStoredAccount { _ in
            LibraryQRCache.shared.clear()
            let calls = Calls()
            let model = LibraryViewModel()
            defer { model.stopTimers() }
            model.backoffSchedule = [0.05]
            model.refreshInterval = 0.1
            model.fetchCode = {
                calls.count += 1
                if calls.count == 1 { throw URLError(.timedOut) }
                return "code-\(calls.count)"
            }
            model.load()
            model.onAppear()
            try await waitUntil { calls.count >= 4 }

            // A request still running would store its code in the shared cache during the next test.
            model.stopTimers()
            await Task.yield()
            try await waitUntil { model.qrPayload == "code-\(calls.count)" }
        }
    }

    @Test func theLastSyncIsWhenTheCodeOnScreenWasIssued() async throws {
        try await Self.withStoredAccount { _ in
            LibraryQRCache.shared.clear()
            let model = LibraryViewModel()
            defer { model.stopTimers() }
            model.fetchCode = { "code-1" }
            let before = Date()
            model.load()
            model.onAppear()
            try await waitUntil { model.qrPayload == "code-1" }
            let issued = try #require(model.codeFetchedAt)
            #expect(issued >= before && issued <= Date())

            NotificationCenter.default.post(name: LibraryService.accountDidChange, object: nil)
            #expect(model.codeFetchedAt == nil)
        }
    }

    @Test func anAccountChangeKeepsAStoredAccountSignedIn() async throws {
        try await Self.withStoredAccount { _ in
            let model = LibraryViewModel()
            NotificationCenter.default.post(name: LibraryService.accountDidChange, object: nil)
            #expect(model.isLoggedIn)
        }
    }

    @Test func aRefusalElsewhereSignsOutAPageBackingOff() async throws {
        try await Self.withStoredAccount { _ in
            LibraryQRCache.shared.clear()
            let model = LibraryViewModel()
            defer { model.stopTimers() }
            model.backoffSchedule = [300]
            model.fetchCode = { throw URLError(.timedOut) }
            model.load()
            model.onAppear()
            try await waitUntil { model.errorMessage != nil }
            #expect(model.isLoggedIn)

            _ = try? await LibraryService.ensureToken { _, _ in throw LibraryServiceError.loginFailed("wrong password") }

            #expect(!model.isLoggedIn)
            #expect(model.errorMessage == nil)
        }
    }

    @Test func aSignInElsewhereKeepsThePageSignedIn() async throws {
        try await Self.withStoredAccount { _ in
            LibraryQRCache.shared.clear()
            let model = LibraryViewModel()
            defer { model.stopTimers() }
            model.backoffSchedule = [300]
            model.fetchCode = { throw URLError(.timedOut) }
            model.load()
            model.onAppear()
            try await waitUntil { model.errorMessage != nil }

            _ = try await LibraryService.ensureToken { _, _ in Self.answer() }

            #expect(model.isLoggedIn)
        }
    }

    @Test func aRetryDuringTheWaitAsksAtOnce() async throws {
        try await Self.withStoredAccount { _ in
            LibraryQRCache.shared.clear()
            let calls = Calls()
            let model = LibraryViewModel()
            defer { model.stopTimers() }
            model.backoffSchedule = [300]
            model.fetchCode = {
                calls.count += 1
                if calls.count == 1 { throw URLError(.timedOut) }
                return "code-\(calls.count)"
            }
            model.load()
            model.onAppear()
            try await waitUntil { model.isWaitingToRetry }

            model.retryNow()

            try await waitUntil { model.qrPayload == "code-2" }
            #expect(!model.isWaitingToRetry)
            #expect(model.errorMessage == nil)
        }
    }

    @Test func aRetryThatFailsStartsTheWaitAgain() async throws {
        try await Self.withStoredAccount { _ in
            LibraryQRCache.shared.clear()
            let calls = Calls()
            let model = LibraryViewModel()
            defer { model.stopTimers() }
            model.backoffSchedule = [300]
            model.fetchCode = {
                calls.count += 1
                throw URLError(.timedOut)
            }
            model.load()
            model.onAppear()
            try await waitUntil { model.isWaitingToRetry }
            #expect(calls.count == 1)

            model.retryNow()

            try await waitUntil { calls.count == 2 && model.isWaitingToRetry }
        }
    }

    @Test func aCodeThatExpiresDuringTheWaitLeavesThePage() async throws {
        try await Self.withStoredAccount { keychain in
            let calls = Calls()
            let model = LibraryViewModel()
            defer { model.stopTimers() }
            model.fetchCode = {
                calls.count += 1
                if calls.count == 1 { return "code-1" }
                throw URLError(.timedOut)
            }
            try await Self.reopenIntoAFailure(model, keychain: keychain)

            model.countdown = 1

            try await waitUntil { model.qrCodeImage == nil }
            #expect(model.qrPayload == nil)
            #expect(model.isWaitingToRetry)
        }
    }

    @Test func aCodeThatExpiresWhileRetryAsksLeavesThePage() async throws {
        try await Self.withStoredAccount { keychain in
            let calls = Calls()
            let model = LibraryViewModel()
            defer {
                calls.isOpen = true
                model.stopTimers()
            }
            model.fetchCode = {
                calls.count += 1
                if calls.count == 1 { return "code-1" }
                if calls.count == 2 { throw URLError(.timedOut) }
                while !calls.isOpen { try await Task.sleep(for: .milliseconds(20)) }
                return "code-3"
            }
            try await Self.reopenIntoAFailure(model, keychain: keychain)
            model.retryNow()
            try await waitUntil { calls.count == 3 }
            #expect(!model.isWaitingToRetry)

            model.countdown = 0

            try await waitUntil { model.qrCodeImage == nil }
            #expect(model.qrPayload == nil)
            calls.isOpen = true
            try await waitUntil { model.qrPayload == "code-3" }
        }
    }

    /// Shows code-1, then fails a request with it still on the page. A request a timer starts runs
    /// outside the test's keychain, so the failure follows the page being shown again.
    private static func reopenIntoAFailure(_ model: LibraryViewModel, keychain: MemoryKeychain) async throws {
        let expiry = Int64((Date().timeIntervalSince1970 + 3_600) * 1_000)
        try keychain.setObject(Data("token".utf8), forKey: AppConstants.KeychainKeys.libraryToken)
        try keychain.setObject(Data(String(expiry).utf8), forKey: AppConstants.KeychainKeys.libraryTokenExpiry)
        LibraryQRCache.shared.clear()
        model.backoffSchedule = [300]
        model.load()
        model.onAppear()
        try await waitUntil { model.qrCodeImage != nil }
        LibraryQRCache.shared.clear()
        model.onDisappear()
        model.onAppear()
        try await waitUntil { model.isWaitingToRetry }
        #expect(model.qrCodeImage != nil)
    }

    private static func refusedOnceAndDue() {
        let firstWait = StoredPasswordLockoutBackoff.retryDelay(afterRefusals: 1)
        LibraryService.setStoredPasswordRefusals((1, Date().addingTimeInterval(-firstWait)), for: testSignIn)
    }

    @Test func aRetryThatSignsInWhileThePageShowsTheFormShowsTheCode() async throws {
        try await Self.withStoredAccount { _ in
            LibraryQRCache.shared.clear()
            Self.refusedOnceAndDue()
            let model = LibraryViewModel()
            defer { model.stopTimers() }
            model.fetchCode = { "code-1" }
            model.load()
            model.onAppear()
            #expect(!model.isLoggedIn)

            _ = try await LibraryService.ensureToken { _, _ in Self.answer() }

            #expect(model.isLoggedIn)
            try await waitUntil { model.qrPayload == "code-1" }
        }
    }

    @Test func aRetryThatSignsInWhileThePageIsAwayFetchesOnceItShows() async throws {
        let calls = Calls()
        try await Self.withStoredAccount { _ in
            LibraryQRCache.shared.clear()
            Self.refusedOnceAndDue()
            let model = LibraryViewModel()
            defer { model.stopTimers() }
            model.fetchCode = {
                calls.count += 1
                return "code-\(calls.count)"
            }
            model.load()
            model.onAppear()
            model.onDisappear()

            _ = try await LibraryService.ensureToken { _, _ in Self.answer() }
            try await Task.sleep(for: .milliseconds(100))

            #expect(model.isLoggedIn)
            #expect(calls.count == 0)
            model.onAppear()
            try await waitUntil { model.qrPayload == "code-1" }
        }
    }

    @Test func aRefusalArmsATryForTheEndOfItsWaitThatSignsInAPageOnTheForm() async throws {
        let calls = Calls()
        let sleeper = ManualSleeper()
        let signIn: @MainActor (String, String) async throws -> LibraryLoginData = { _, _ in
            calls.count += 1
            if calls.count == 1 { throw LibraryServiceError.loginFailed("wrong password") }
            return Self.answer()
        }
        try await Self.withStoredAccount { _ in
            LibraryQRCache.shared.clear()
            _ = try? await LibraryService.ensureToken(signIn: signIn, retrySleep: { await sleeper.sleep(for: $0) })
            let model = LibraryViewModel()
            defer { model.stopTimers() }
            model.fetchCode = { "code-1" }
            model.load()
            model.onAppear()
            #expect(!model.isLoggedIn)

            let waiting = try #require(LibraryService.storedPasswordRetry)
            try await sleeper.waitUntilArmed()
            let wait = try #require(await sleeper.requestedDurations.first)
            #expect(wait > .seconds(9) && wait <= .seconds(10))

            Self.refusedOnceAndDue()
            await sleeper.fire()
            await waiting.value

            #expect(calls.count == 2)
            #expect(model.isLoggedIn)
            try await waitUntil { model.qrPayload == "code-1" }
        }
    }

    @Test func anAutomaticSignInHeldBackArmsATryForWhatIsLeftOfTheWait() async throws {
        let calls = Calls()
        let sleeper = ManualSleeper()
        try await Self.withStoredAccount { _ in
            LibraryService.setStoredPasswordRefusals((2, Date().addingTimeInterval(-20)), for: testSignIn)
            let signedIn = await LibraryService.signInIfCredentialed(
                signIn: { _, _ in
                    calls.count += 1
                    return Self.answer()
                },
                retrySleep: { await sleeper.sleep(for: $0) }
            )
            #expect(!signedIn)
            try await sleeper.waitUntilArmed()
            let wait = try #require(await sleeper.requestedDurations.first)
            #expect(wait > .seconds(39) && wait <= .seconds(40))

            await sleeper.fire()
            try await sleeper.waitUntilArmed(atLeast: 2)
            #expect(calls.count == 0)
        }
    }

    @Test func aTryThatCannotReachTheServerArmsALongerOne() async throws {
        let calls = Calls()
        let sleeper = ManualSleeper()
        let signIn: @MainActor (String, String) async throws -> LibraryLoginData = { _, _ in
            calls.count += 1
            switch calls.count {
            case 1: throw LibraryServiceError.loginFailed("wrong password")
            case 2: throw URLError(.notConnectedToInternet)
            default: return Self.answer()
            }
        }
        try await Self.withStoredAccount { _ in
            _ = try? await LibraryService.ensureToken(signIn: signIn, retrySleep: { await sleeper.sleep(for: $0) })
            try await sleeper.waitUntilArmed()

            Self.refusedOnceAndDue()
            await sleeper.fire()
            try await sleeper.waitUntilArmed(atLeast: 2)
            #expect(calls.count == 2)
            #expect(await sleeper.requestedDurations.last == .seconds(StoredPasswordLockoutBackoff.retryDelay(afterRefusals: 2)))

            let waiting = try #require(LibraryService.storedPasswordRetry)
            await sleeper.fire()
            await waiting.value
            #expect(calls.count == 3)
            #expect(LibraryService.isTokenValid)
        }
    }

    enum HeldTryEnd: String, CaseIterable, CustomTestStringConvertible {
        case unreachable
        case refused

        var testDescription: String { rawValue }
    }

    @Test(arguments: HeldTryEnd.allCases)
    func aTypedSignInDuringATryKeepsItFromArmingAnother(end: HeldTryEnd) async throws {
        let calls = Calls()
        let sleeper = ManualSleeper()
        let held = AsyncStream<Void>.makeStream()
        let signIn: @MainActor (String, String) async throws -> LibraryLoginData = { _, _ in
            calls.count += 1
            if calls.count == 1 { throw LibraryServiceError.loginFailed("wrong password") }
            for await _ in held.stream { break }
            switch end {
            case .unreachable: throw URLError(.notConnectedToInternet)
            case .refused: throw LibraryServiceError.loginFailed("wrong password")
            }
        }
        try await Self.withStoredAccount { _ in
            let username = try #require(LibraryService.storedUsername)
            _ = try? await LibraryService.ensureToken(signIn: signIn, retrySleep: { await sleeper.sleep(for: $0) })
            let waiting = try #require(LibraryService.storedPasswordRetry)
            try await sleeper.waitUntilArmed()

            Self.refusedOnceAndDue()
            await sleeper.fire()
            try await waitUntil { calls.count == 2 }
            _ = try? await LibraryService.login(username: username, password: "typed", request: { _, _ in
                throw LibraryServiceError.loginFailed("wrong password")
            })
            held.continuation.yield()
            await waiting.value

            #expect(LibraryService.storedPasswordRetry == nil)
            #expect(await sleeper.armedCount == 1)
            #expect(LibraryService.storedPasswordRefusals.count == (end == .refused ? 2 : 1))
        }
    }

    enum RetryEnd: String, CaseIterable, CustomTestStringConvertible {
        case savedCredentials
        case signOut
        case typedSignIn

        var testDescription: String { rawValue }
    }

    @Test(arguments: RetryEnd.allCases)
    func aWaitingTryIsDroppedByNewCredentialsASignOutOrATypedSignIn(end: RetryEnd) async throws {
        let calls = Calls()
        let sleeper = ManualSleeper()
        try await Self.withStoredAccount { _ in
            let username = try #require(LibraryService.storedUsername)
            _ = try? await LibraryService.ensureToken(
                signIn: { _, _ in
                    calls.count += 1
                    throw LibraryServiceError.loginFailed("wrong password")
                },
                retrySleep: { await sleeper.sleep(for: $0) }
            )
            let waiting = try #require(LibraryService.storedPasswordRetry)

            switch end {
            case .savedCredentials:
                LibraryService.saveCredentials(username: username, password: "new")
            case .signOut:
                LibraryService.signOutLibraryOnly()
            case .typedSignIn:
                _ = try? await LibraryService.login(username: username, password: "typed", request: { _, _ in
                    throw LibraryServiceError.loginFailed("wrong password")
                })
            }
            #expect(LibraryService.storedPasswordRetry == nil)

            await sleeper.fire()
            await waiting.value
            #expect(calls.count == 1)
        }
    }

    @Test func thePauseRunsFromTheFailure() {
        let failure = Date(timeIntervalSince1970: 1_000_000)
        #expect(!CredentialPost.unansweredPauseLasts(since: nil, now: failure))
        #expect(CredentialPost.unansweredPauseLasts(since: failure, now: failure.addingTimeInterval(60)))
        #expect(!CredentialPost.unansweredPauseLasts(since: failure, now: failure.addingTimeInterval(CredentialPost.unansweredPause)))
        #expect(!CredentialPost.unansweredPauseLasts(since: failure, now: failure.addingTimeInterval(-60)))
    }

    /// What the library answers to a wrong password is unverified.
    @Test func aClientErrorAnswerIsARefusal() {
        #expect(Self.refusesAnswer(withStatus: 401))
        #expect(!Self.refusesAnswer(withStatus: 403))
        #expect(Self.refusesAnswer(withStatus: 403, body: #"{"error": {"code": 1, "message": "wrong password"}}"#))
        #expect(!Self.refusesAnswer(withStatus: 429))
        #expect(!Self.refusesAnswer(withStatus: 503))
    }
}
#endif
