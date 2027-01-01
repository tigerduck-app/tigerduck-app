import Foundation

enum TransientRetry {
    nonisolated struct Policy: Sendable {
        let delays: [Duration]
        let sleep: @Sendable (Duration) async -> Void
        var passwordPosts: @Sendable () -> SchoolPasswordPosts.Sent = { SchoolPasswordPosts.sentStoredPasswordPosts }

        static let standard = Policy(
            delays: [.seconds(1), .seconds(3), .seconds(5)],
            sleep: { try? await AppClock.sleep(until: ContinuousClock.now + $0) }
        )
        static let none = Policy(delays: [], sleep: { _ in })
    }

    @TaskLocal nonisolated static var policyForTesting: Policy?

    nonisolated static var policy: Policy {
        if let policyForTesting { return policyForTesting }
        let isTestHost = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        return isTestHost || DemoRequestRefusal.isRefusing ? .none : .standard
    }

    /// `operation`'s answer, asked again after each wait of the policy while it fails with a
    /// passing failure; then the last failure. `server` shows as loading from the first failure on.
    /// A try during which the stored password was posted, or that began while a sign-in that
    /// posted it was still under way and may have joined it, is the last, and so is one followed by
    /// another read's post that failed, whose answer it waits for: the school may have counted a
    /// refusal whose answer was lost.
    nonisolated static func run<T>(
        for server: ServerKind? = nil,
        isolation: isolated (any Actor)? = #isolation,
        _ operation: () async throws -> T
    ) async throws -> T {
        let policy = policy
        var failures = 0
        while true {
            let passwordPosts = policy.passwordPosts()
            do {
                let answer = try await operation()
                if failures > 0 { await RetryWaits.shared.ended(for: server) }
                return answer
            } catch {
                let host = isTransient(error) ? unreachedHost(error) : nil
                SchoolHostPauses.shared.noteUnreachable(host)
                guard failures < policy.delays.count, isTransient(error), !Task.isCancelled,
                      !SchoolHostPauses.shared.staysUnreachable(host),
                      !passwordPosts.isUnanswered, policy.passwordPosts().count == passwordPosts.count
                else {
                    if failures > 0 { await RetryWaits.shared.ended(for: server) }
                    throw error
                }
                if failures == 0 { await RetryWaits.shared.began(for: server) }
                repeat {
                    await RetryWaits.shared.wait(policy.delays[failures], sleep: policy.sleep)
                } while policy.passwordPosts().isUnanswered && !Task.isCancelled
                failures += 1
                if Task.isCancelled || policy.passwordPosts().failed != passwordPosts.failed {
                    await RetryWaits.shared.ended(for: server)
                    throw error
                }
            }
        }
    }

    nonisolated static func reachable(
        isolation: isolated (any Actor)? = #isolation, _ isReachable: () async -> Bool
    ) async -> Bool {
        let answered: Void? = try? await run(isolation: isolation) {
            guard await isReachable() else { throw URLError(.notConnectedToInternet) }
        }
        return answered != nil
    }

    /// Whether the same request may succeed when sent again: the network or the server failed,
    /// and nobody refused it. A refused sign-in is never one, since the school counts each
    /// toward a lockout.
    nonisolated static func isTransient(_ error: any Error) -> Bool {
        switch error {
        case let error as URLError:
            return connectivityCodes.contains(error.code)
        case let error as MoodleWebserviceError:
            switch error {
            case .transientNetwork(_, let code, _): return code.map(connectivityCodes.contains) ?? true
            case .httpStatus(let code): return code >= 500
            default: return false
            }
        case let error as PushAPIError:
            if case .httpStatus(let code, _, _) = error { return code >= 500 }
            return false
        case let error as SSOLoginError:
            if case .networkError(let underlying) = error { return isTransient(underlying) }
            return false
        case let error as CourseServiceError:
            if case .networkError(let underlying) = error { return isTransient(underlying) }
            return false
        case let error as SchoolServerError:
            return error.status >= 500
        #if os(iOS)
        case let error as MailClientError:
            return error == .unreachable
        #endif
        default:
            return false
        }
    }

    nonisolated private static func unreachedHost(_ error: any Error) -> URL? {
        switch error {
        case let error as URLError where unreachedCodes.contains(error.code): error.failingURL
        case MoodleWebserviceError.transientNetwork(_, let code?, let url) where unreachedCodes.contains(code): url
        case SSOLoginError.networkError(let underlying), CourseServiceError.networkError(let underlying): unreachedHost(underlying)
        default: nil
        }
    }

    nonisolated private static let unreachedCodes: Set<URLError.Code> = [.timedOut, .cannotConnectToHost, .networkConnectionLost]

    /// The device could not reach the server, as opposed to a server that answered no.
    nonisolated static func isOffline(_ error: any Error) -> Bool {
        guard let code = (error as? URLError)?.code else { return false }
        return connectivityCodes.contains(code)
    }

    nonisolated static let connectivityCodes: Set<URLError.Code> = [
        .timedOut, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost, .dnsLookupFailed,
        .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff,
    ]

    static func hurry() {
        RetryWaits.shared.endWaits()
    }
}

final class RetryWaits {
    static let shared = RetryWaits()

    private var waits: [UUID: Task<Void, Never>] = [:]
    private let tracker = ServerStatusTracker.shared

    func began(for server: ServerKind?) {
        if let server { tracker.noteRetrying(server, began: true) }
    }

    func ended(for server: ServerKind?) {
        if let server { tracker.noteRetrying(server, began: false) }
    }

    func wait(_ delay: Duration, sleep: @escaping @Sendable (Duration) async -> Void) async {
        let id = UUID()
        let nap = Task { await sleep(delay) }
        waits[id] = nap
        await withTaskCancellationHandler { await nap.value } onCancel: { nap.cancel() }
        waits[id] = nil
    }

    func endWaits() {
        for nap in waits.values { nap.cancel() }
    }
}
