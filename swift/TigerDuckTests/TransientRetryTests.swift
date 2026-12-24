import Foundation
import os
import Testing
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct TransientRetryTests {
    private final class Fetch {
        var failures: [any Error]
        private(set) var tries = 0

        init(failing failures: [any Error]) { self.failures = failures }

        func run() throws -> Int {
            tries += 1
            if !failures.isEmpty { throw failures.removeFirst() }
            return tries
        }
    }

    private static func policy(_ sleeper: ManualSleeper) -> TransientRetry.Policy {
        .init(delays: TransientRetry.Policy.standard.delays, sleep: { await sleeper.sleep(for: $0) }) { .init() }
    }

    private static func answer(of fetch: Fetch, for server: ServerKind? = nil) async -> (Result<Int, any Error>, [Duration]) {
        let sleeper = ManualSleeper()
        let run = Task {
            await TransientRetry.$policyForTesting.withValue(policy(sleeper)) { () -> Result<Int, any Error> in
                do {
                    return .success(try await TransientRetry.run(for: server) { try fetch.run() })
                } catch {
                    return .failure(error)
                }
            }
        }
        let firing = Task {
            var fired = 0
            while !Task.isCancelled {
                if await sleeper.armedCount > fired {
                    fired += 1
                    await sleeper.fire()
                }
                await Task.yield()
            }
        }
        let result = await run.value
        firing.cancel()
        return (result, await sleeper.requestedDurations)
    }

    @Test("a fetch that keeps failing is asked again after 1, 3 and 5 seconds, then fails")
    func waitsThenFails() async {
        let fetch = Fetch(failing: Array(repeating: URLError(.timedOut), count: 4))

        let (result, waits) = await Self.answer(of: fetch)

        #expect(waits == [.seconds(1), .seconds(3), .seconds(5)])
        #expect(fetch.tries == 4)
        #expect((try? result.get()) == nil)
    }

    @Test("a fetch that answers on its second try is not a failure")
    func secondTryAnswers() async throws {
        let fetch = Fetch(failing: [URLError(.networkConnectionLost)])

        let (result, waits) = await Self.answer(of: fetch)

        #expect(try result.get() == 2)
        #expect(waits == [.seconds(1)])
    }

    @Test("a refusal is not sent again", arguments: [
        SSOLoginError.loginFailed(reason: nil) as any Error,
        SSOLoginError.signInNotAccepted,
        SSOLoginError.signInWaiting,
        SSOLoginError.interactiveLoginRequired,
        MoodleWebserviceError.invalidToken,
        MoodleWebserviceError.signInNotAccepted,
        MoodleWebserviceError.signInWaiting,
        MoodleWebserviceError.invalidCredentials,
        MoodleWebserviceError.siteMaintenance,
        MoodleWebserviceError.httpStatus(code: 403),
        MoodleWebserviceError.network(URLError(.serverCertificateUntrusted)),
        PushAPIError.httpStatus(401, body: ""),
        PushAPIError.notSignedIn,
        LibraryServiceError.loginFailed(""),
        CourseServiceError.notAuthenticated,
        NTUSTScoreServiceError.redirectedToSSO(landedHost: "ssoam.ntust.edu.tw"),
        URLError(.userAuthenticationRequired),
        URLError(.serverCertificateUntrusted),
        URLError(.cancelled),
        URLError(.badServerResponse),
        LibraryServiceError.networkError(URLError(.timedOut)),
        CourseEvaluationError.pageChanged,
        CancellationError(),
    ])
    func refusalsAreNotRetried(refusal: any Error) async {
        let fetch = Fetch(failing: [refusal])

        let (result, waits) = await Self.answer(of: fetch)

        #expect(fetch.tries == 1)
        #expect(waits.isEmpty)
        #expect((try? result.get()) == nil)
    }

    @Test("a lost network or a failing server is worth another try", arguments: [
        URLError(.timedOut) as any Error,
        URLError(.notConnectedToInternet),
        URLError(.cannotConnectToHost),
        MoodleWebserviceError.transientNetwork(underlying: ""),
        MoodleWebserviceError.network(URLError(.timedOut)),
        MoodleWebserviceError.httpStatus(code: 502),
        PushAPIError.httpStatus(503, body: ""),
        SSOLoginError.networkError(URLError(.timedOut)),
        CourseServiceError.networkError(URLError(.dnsLookupFailed)),
        SchoolServerError(status: 503),
    ])
    func passingFailures(failure: any Error) {
        #expect(TransientRetry.isTransient(failure))
    }

    @Test("a try that posted the stored password is the last, whatever its failure")
    func aPasswordPostIsNotSentAgain() async {
        let sleeper = ManualSleeper()
        let posts = OSAllocatedUnfairLock(initialState: SchoolPasswordPosts.Sent())
        var policy = Self.policy(sleeper)
        policy.passwordPosts = { posts.withLock { $0 } }
        var tries = 0

        let answer: Int? = await TransientRetry.$policyForTesting.withValue(policy) {
            try? await TransientRetry.run {
                tries += 1
                posts.withLock { $0.count += 1 }
                throw URLError(.timedOut)
            }
        }

        #expect(answer == nil)
        #expect(tries == 1)
        #expect(await sleeper.requestedDurations.isEmpty)
    }

    @Test("a try that began while a sign-in's password post was unanswered is the last")
    func aJoinedPasswordPostIsNotSentAgain() async {
        let sleeper = ManualSleeper()
        var policy = Self.policy(sleeper)
        policy.passwordPosts = { .init(count: 1, isUnanswered: true) }
        var tries = 0

        let answer: Int? = await TransientRetry.$policyForTesting.withValue(policy) {
            try? await TransientRetry.run {
                tries += 1
                throw MoodleWebserviceError.network(URLError(.timedOut))
            }
        }

        #expect(answer == nil)
        #expect(tries == 1)
        #expect(await sleeper.requestedDurations.isEmpty)
    }

    @Test("another read's password post is waited for, and ends the tries when it failed", arguments: [0, 1])
    func aPostThatFailedMeanwhileEndsTheTries(failed: Int) async throws {
        let sleeper = ManualSleeper()
        let posts = OSAllocatedUnfairLock(initialState: SchoolPasswordPosts.Sent())
        var policy = Self.policy(sleeper)
        policy.passwordPosts = { posts.withLock { $0 } }
        let fetch = Fetch(failing: [SchoolServerError(status: 503)])

        let run = Task { [policy] in
            await TransientRetry.$policyForTesting.withValue(policy) {
                try? await TransientRetry.run { try fetch.run() }
            }
        }
        try await sleeper.waitUntilArmed()
        posts.withLock { $0 = .init(count: 1, isUnanswered: true) }
        await sleeper.fire()
        try await sleeper.waitUntilArmed(atLeast: 2)
        #expect(fetch.tries == 1)
        posts.withLock { $0 = .init(count: 1, failed: failed) }
        await sleeper.fire()

        #expect((await run.value == nil) == (failed == 1))
        #expect(fetch.tries == 2 - failed)
    }

    @Test("a source shows as loading from its first failure until its last try ends")
    func marksItsSource() async throws {
        let sleeper = ManualSleeper()
        let fetch = Fetch(failing: [URLError(.timedOut)])
        let tracker = ServerStatusTracker.shared
        #expect(!tracker.isRetrying(.courseSelection))

        let run = Task {
            await TransientRetry.$policyForTesting.withValue(Self.policy(sleeper)) {
                try? await TransientRetry.run(for: .courseSelection) { try fetch.run() }
            }
        }
        try await sleeper.waitUntilArmed()
        let whileWaiting = tracker.isRetrying(.courseSelection)
        await sleeper.fire()
        let answer = await run.value

        #expect(whileWaiting)
        #expect(answer == 2)
        #expect(!tracker.isRetrying(.courseSelection))
    }

    @Test("a refresh the user asks for ends the wait, and the next try runs at once")
    func hurryEndsTheWait() async throws {
        let sleeper = ManualSleeper()
        let fetch = Fetch(failing: [URLError(.timedOut)])

        let run = Task {
            await TransientRetry.$policyForTesting.withValue(Self.policy(sleeper)) {
                try? await TransientRetry.run { try fetch.run() }
            }
        }
        try await sleeper.waitUntilArmed()
        TransientRetry.hurry()

        #expect(await run.value == 2)
    }

    @Test("a fetch cancelled while it waits is not sent again")
    func cancelledWhileWaiting() async throws {
        let sleeper = ManualSleeper()
        let fetch = Fetch(failing: [URLError(.timedOut)])

        let run = Task {
            await TransientRetry.$policyForTesting.withValue(Self.policy(sleeper)) {
                try? await TransientRetry.run(for: .courseSelection) { try fetch.run() }
            }
        }
        try await sleeper.waitUntilArmed()
        run.cancel()

        #expect(await run.value == nil)
        #expect(fetch.tries == 1)
        #expect(!ServerStatusTracker.shared.isRetrying(.courseSelection))
    }

    @Test("without a network the check is asked again before the page says so")
    func reachabilityIsAskedAgain() async {
        var answers = [false, false, true]
        let sleeper = ManualSleeper()
        let firing = Task {
            var fired = 0
            while !Task.isCancelled {
                if await sleeper.armedCount > fired {
                    fired += 1
                    await sleeper.fire()
                }
                await Task.yield()
            }
        }

        let reachable = await TransientRetry.$policyForTesting.withValue(Self.policy(sleeper)) {
            await TransientRetry.reachable { answers.removeFirst() }
        }
        firing.cancel()

        #expect(reachable)
        #expect(answers.isEmpty)
    }

    @Test("tests run without the waits unless they ask for them")
    func noWaitsUnderTest() async {
        let fetch = Fetch(failing: [URLError(.timedOut)])

        let answer = try? await TransientRetry.run { try fetch.run() }

        #expect(answer == nil)
        #expect(fetch.tries == 1)
    }

    @Test("the dot shows only a load under way and a failure", arguments: [
        (ServerStatus.ok, false, false),
        (.unknown, false, false),
        (.failed, false, true),
        (.ok, true, true),
        (.unknown, true, true),
        (.failed, true, true),
    ])
    func dotIsShown(summary: ServerStatus, isLoading: Bool, shown: Bool) {
        #expect(SyncStatusDot.isShown(summary: summary, isLoading: isLoading, showsDetails: false) == shown)
    }

    @Test("a pull shows the dot whatever the status, so its ring has somewhere to fill",
          arguments: [ServerStatus.ok, .unknown, .failed])
    func dotIsShownWhilePulled(summary: ServerStatus) {
        #expect(SyncStatusDot.isShown(summary: summary, isLoading: false, showsDetails: false, isPulled: true))
    }
}
