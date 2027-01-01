import Foundation

@MainActor
enum LibraryPasswordRetry {
    private(set) static var task: Task<Void, Never>?
    private static var misses = 0

    static var unansweredPost: (at: Date, error: any Error)?

    static func noteUnanswered(_ error: any Error) {
        if mayHaveReachedLibrary(error) { unansweredPost = (Date(), error) }
    }

    static func mayHaveReachedLibrary(_ error: any Error) -> Bool {
        switch error {
        case LibraryServiceError.credentialsNotFound: false
        case LibraryServiceError.networkError(let underlying): SchoolPasswordPosts.leavesUnanswered(underlying)
        case is LibraryServiceError: true
        default: SchoolPasswordPosts.leavesUnanswered(error)
        }
    }

    static func checkPause() throws {
        if let post = unansweredPost, CredentialPost.unansweredPauseLasts(since: post.at, now: Date()) { throw post.error }
    }

    static func endPauseForTryByHand() {
        if case LibraryServiceError.networkError(let underlying as URLError)? = unansweredPost?.error,
           underlying.userInfo["statusCode"] as? Int == 429 { return }
        unansweredPost = nil
    }

    static func retryStoredPasswordWhenWaitEnds(
        signIn: @escaping @MainActor (String, String) async throws -> LibraryLoginData,
        retrySleep: @escaping @Sendable (Duration) async -> Void
    ) {
        misses = 0
        let now = Date()
        guard let retryAt = StoredPasswordLockoutBackoff.library.retryAt(now: now) else { return cancel() }
        start(after: max(0, retryAt.timeIntervalSince(now)), signIn: signIn, retrySleep: retrySleep)
    }

    private static func start(
        after wait: TimeInterval,
        signIn: @escaping @MainActor (String, String) async throws -> LibraryLoginData,
        retrySleep: @escaping @Sendable (Duration) async -> Void
    ) {
        cancel()
        task = AccountSession.library.task { librarySignIn in
            await retrySleep(.seconds(wait))
            guard !Task.isCancelled, librarySignIn.isCurrent else { return }
            guard LibraryService.storedPasswordPostIsDue(now: Date()) else {
                task = nil
                return retryStoredPasswordWhenWaitEnds(signIn: signIn, retrySleep: retrySleep)
            }
            let refusals = LibraryService.storedPasswordRefusals.count
            let signedIn = (try? await LibraryService.ensureToken(signIn: signIn, retrySleep: retrySleep)) != nil
            guard !Task.isCancelled else { return }
            task = nil
            guard !signedIn, librarySignIn.isCurrent, refusals > 0,
                  LibraryService.storedPasswordRefusals.count == refusals else { return }
            misses += 1
            start(
                after: StoredPasswordLockoutBackoff.retryDelay(afterRefusals: refusals + misses),
                signIn: signIn, retrySleep: retrySleep
            )
        }
    }

    static func cancel() {
        task?.cancel()
        task = nil
    }
}
