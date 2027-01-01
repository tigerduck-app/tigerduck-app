import Defaults
import Foundation
import os

nonisolated enum SchoolPasswordPosts {
    static var storedPasswordRefusals: (count: Int, last: Date?) { StoredPasswordLockoutBackoff.ntust.refusals }

    static func setStoredPasswordRefusals(
        _ refusals: (count: Int, last: Date?), wrongPassword: Bool = false, for signIn: SignIn
    ) {
        StoredPasswordLockoutBackoff.ntust.setRefusals(refusals, for: signIn)
        Defaults[.ntustStoredPasswordWrong, for: signIn] = wrongPassword
        Defaults[.ntustStoredPasswordUnansweredAt, for: signIn] = nil
    }

    /// A wait after the school said the stored password is wrong still asks for it again; a wait
    /// after any other refusal does not.
    static var storedPasswordIsWrong: Bool { Defaults[.ntustStoredPasswordWrong] }

    static let storedPasswordPostWaits = Notification.Name("TigerDuck.storedPasswordPostWaits")
    static let storedPasswordRetryAtKey = "retryAt"

    static func storedPasswordRetryAt(now: Date = Date()) -> Date? {
        StoredPasswordLockoutBackoff.ntust.retryAt(now: now)
    }

    static func storedPasswordPostMustWait(now: Date = Date()) -> Bool {
        guard let retryAt = storedPasswordRetryAt(now: now), retryAt > now else {
            return CredentialPost.unansweredPauseLasts(since: Defaults[.ntustStoredPasswordUnansweredAt], now: now)
        }
        announceStoredPasswordWait(until: retryAt)
        return true
    }

    static func noteStoredPasswordUnanswered(at now: Date = Date(), for signIn: SignIn) {
        Defaults[.ntustStoredPasswordUnansweredAt, for: signIn] = now
    }

    /// Only for an error that ended a sign-in which posted the password.
    static func leavesUnanswered(_ error: any Error, wasRedirected: Bool = false) -> Bool {
        switch error {
        case is CancellationError, SSOLoginError.interactiveLoginRequired: false
        case let error as URLError: wasRedirected || CredentialPost.mayHaveArrived(error)
        case SSOLoginError.networkError(let underlying): leavesUnanswered(underlying, wasRedirected: wasRedirected)
        case let error as SSOLoginError: !error.isSchoolAnswer
        case MoodleWebserviceError.transientNetwork(_, let code?, _): wasRedirected || CredentialPost.mayHaveArrived(URLError(code))
        default: !MoodleWebserviceError.isRefusal(error)
        }
    }

    /// `wrongPassword` is nil for a site whose refusal does not say why, which leaves what the
    /// school said last.
    static func noteStoredPasswordRefused(at now: Date = Date(), wrongPassword: Bool? = nil, for signIn: SignIn) {
        if let wrongPassword { Defaults[.ntustStoredPasswordWrong, for: signIn] = wrongPassword }
        announceStoredPasswordWait(until: StoredPasswordLockoutBackoff.ntust.recordRefusalAndNextPost(at: now, for: signIn))
    }

    private static func announceStoredPasswordWait(until retryAt: Date) {
        Task { @MainActor in
            NotificationCenter.default.post(
                name: storedPasswordPostWaits, object: nil, userInfo: [storedPasswordRetryAtKey: retryAt]
            )
        }
    }

    static func forgetStoredPasswordRefusals(for signIn: SignIn) {
        setStoredPasswordRefusals((0, nil), for: signIn)
    }

    /// `count` posts of the stored password this launch; `isUnanswered` while the automatic
    /// sign-in that sent the last one is still under way; `failed` the automatic sign-ins that sent
    /// one and failed.
    struct Sent: Sendable {
        var count = 0
        var isUnanswered = false
        var failed = 0
    }

    private static let storedPasswordPostsSent = OSAllocatedUnfairLock(initialState: (sent: Sent(), wasRedirected: false, wasTaken: false))
    @TaskLocal private static var isSigningInAutomatically = false

    static var sentStoredPasswordPosts: Sent { storedPasswordPostsSent.withLock { $0.sent } }

    static func noteStoredPasswordPosted() {
        storedPasswordPostsSent.withLock {
            $0.sent.count += 1
            guard isSigningInAutomatically else { return }
            $0.sent.isUnanswered = true
            ($0.wasRedirected, $0.wasTaken) = (false, false)
        }
    }

    /// `response` is the one after redirects: the school sends the browser on from its sign-in host,
    /// by a redirect or by a page with a form for the service, only once it took the password.
    static func tookPassword(_ response: URLResponse, page: String?) -> Bool {
        guard let url = response.url else { return false }
        guard CredentialPost.isSignInTarget(url) else { return true }
        guard let page, !HTMLParser.looksLikeSSOLoginBody(page) else { return false }
        return HTMLParser.findOIDCBridgeForm(page) != nil
    }

    static func noteTaken() {
        guard isSigningInAutomatically else { return }
        storedPasswordPostsSent.withLock { $0.wasTaken = true }
    }

    static func postDelegate() -> CredentialPostDelegate {
        guard isSigningInAutomatically else { return CredentialPostDelegate() }
        return CredentialPostDelegate { url in
            storedPasswordPostsSent.withLock {
                $0.wasRedirected = true
                if !CredentialPost.isSignInTarget(url) { $0.wasTaken = true }
            }
        }
    }

    private static func noteAutomaticSignInSucceeded() {
        storedPasswordPostsSent.withLock { $0.sent.isUnanswered = false }
    }

    private static func automaticSignInLeftPostUnanswered(_ error: any Error) -> Bool {
        let post = storedPasswordPostsSent.withLock { post in
            defer { if post.sent.isUnanswered { (post.sent.failed, post.sent.isUnanswered) = (post.sent.failed + 1, false) } }
            return post
        }
        guard post.sent.isUnanswered, !post.wasTaken else { return false }
        return leavesUnanswered(error, wasRedirected: post.wasRedirected)
    }

    private static let storedPasswordPosts = AsyncSerialLock()

    static func storedPasswordPostsWaiting() async -> Int {
        await storedPasswordPosts.waiterCount
    }

    /// Two automatic posts at once would each post a password the school refused before either
    /// counted the refusal, and the school counts both toward the lockout.
    nonisolated(nonsending) static func postingStoredPassword<T>(
        for signIn: SignIn,
        now: () -> Date = { Date() },
        _ body: nonisolated(nonsending) () async throws -> T
    ) async rethrows -> T {
        await storedPasswordPosts.acquire()
        do {
            let result = try await $isSigningInAutomatically.withValue(true) { try await body() }
            noteAutomaticSignInSucceeded()
            await storedPasswordPosts.release()
            return result
        } catch {
            if automaticSignInLeftPostUnanswered(error) {
                noteStoredPasswordUnanswered(at: now(), for: signIn)
            }
            await storedPasswordPosts.release()
            throw error
        }
    }
}
