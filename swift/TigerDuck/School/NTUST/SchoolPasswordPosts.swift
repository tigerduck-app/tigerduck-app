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
        guard let retryAt = storedPasswordRetryAt(now: now), retryAt > now else { return false }
        announceStoredPasswordWait(until: retryAt)
        return true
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

    private static let storedPasswordPostsSent = OSAllocatedUnfairLock(initialState: (sent: Sent(), isSigningIn: false))

    static var sentStoredPasswordPosts: Sent { storedPasswordPostsSent.withLock { $0.sent } }

    static func noteStoredPasswordPosted() {
        storedPasswordPostsSent.withLock {
            $0.sent.count += 1
            $0.sent.isUnanswered = $0.isSigningIn
        }
    }

    private static func noteAutomaticSignIn(began: Bool, failed: Bool = false) {
        storedPasswordPostsSent.withLock {
            $0.isSigningIn = began
            if failed, $0.sent.isUnanswered { $0.sent.failed += 1 }
            $0.sent.isUnanswered = false
        }
    }

    private static let storedPasswordPosts = AsyncSerialLock()

    static func storedPasswordPostsWaiting() async -> Int {
        await storedPasswordPosts.waiterCount
    }

    /// Two automatic posts at once would each post a password the school refused before either
    /// counted the refusal, and the school counts both toward the lockout.
    nonisolated(nonsending) static func postingStoredPassword<T>(
        _ body: nonisolated(nonsending) () async throws -> T
    ) async rethrows -> T {
        await storedPasswordPosts.acquire()
        noteAutomaticSignIn(began: true)
        do {
            let result = try await body()
            noteAutomaticSignIn(began: false)
            await storedPasswordPosts.release()
            return result
        } catch {
            noteAutomaticSignIn(began: false, failed: true)
            await storedPasswordPosts.release()
            throw error
        }
    }
}
