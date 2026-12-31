import Foundation

enum ClassroomUsageError: LocalizedError, Equatable {
    case notSignedIn
    case unreadable
    case dateUnavailable

    var errorDescription: String? {
        switch self {
        case .notSignedIn: String(localized: "common_not_signed_in")
        case .unreadable, .dateUnavailable: String(localized: "error_invalid_server_response")
        }
    }
}

/// The main campus's room use for a date, from the room booking system (cour01), an ASP.NET
/// WebForms site: every postback sends back the form state of the page before it, and the site
/// answers one session's requests one at a time, a second or more each however few rooms they
/// ask for. Each read starts from a new query page and keeps no page after it: a page left over
/// would post the date it already shows, which the site's calendar may answer from that state
/// (https://github.com/tigerduck-app/tigerduck-app/issues/513), and its state holds the grid,
/// bookers' names included.
@MainActor
final class ClassroomUsageService {
    static let queryURL = URL.knownGood(
        "https://cour01.ntust.edu.tw/classroom_user/classroom_usecondition.aspx"
    )

    static let shared = ClassroomUsageService(
        session: NTUSTSessionManager.shared.session,
        queryURL: queryURL,
        signIn: { url, credentials in
            try await SSOLoginService.ensureServiceLogin(
                session: NTUSTSessionManager.shared.session,
                serviceURL: url,
                studentId: credentials.studentId,
                password: credentials.password,
                for: credentials.signIn
            )
        },
        files: ClassroomUsageFiles()
    )

    static let todayFreshness = FreshnessPolicy(lifetime: 15 * 60)
    static let laterFreshness = FreshnessPolicy(lifetime: 3 * 60 * 60)
    static let keptLimit = FreshnessPolicy(lifetime: 7 * 24 * 60 * 60)
    static let standInLimit = FreshnessPolicy(lifetime: 12 * 60 * 60)

    nonisolated struct KeptUsage: Codable, Equatable, Sendable {
        let usage: CampusUsage
        let fetchedAt: Date
    }

    struct Credentials: Sendable {
        let studentId: String
        let password: String
        let signIn: SignIn
    }

    typealias ServiceSignIn = @MainActor (_ serviceURL: URL, _ credentials: Credentials) async throws -> Bool
    typealias LogFailure = @MainActor (any Error) -> Void

    private let pages: ClassroomUsagePages
    private let now: @MainActor () -> Date
    private let logFailure: LogFailure
    private let files: ClassroomUsageFiles?

    private var reads = SignInBound(empty: Reads())
    private var isFetching = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(
        session: URLSession,
        queryURL: URL,
        signIn: @escaping ServiceSignIn,
        files: ClassroomUsageFiles? = nil,
        timeouts: (load: TimeInterval, post: TimeInterval) = (60, 15),
        now: @escaping @MainActor () -> Date = { Date() },
        logFailure: @escaping LogFailure = { AppLogger.captureError($0, context: ["service": "classroomUsage"]) }
    ) {
        pages = ClassroomUsagePages(session: session, queryURL: queryURL, signIn: signIn, timeouts: timeouts)
        self.files = files
        self.now = now
        self.logFailure = logFailure
    }

    var siteStatus: ServerStatus { reads.value.siteStatus }

    func keptUsage(on day: Date) -> KeptUsage? {
        guard let entry = kept[ClassroomUsageParser.dayNumber(of: day)],
              Self.keptLimit.isFresh(storedAt: entry.fetchedAt, now: now()) else { return nil }
        return entry
    }

    func standsIn(readAt: Date) -> Bool {
        Self.standInLimit.isFresh(storedAt: readAt, now: now())
    }

    func usage(
        on day: Date, isToday: Bool, force: Bool, credentials: Credentials,
        progress: @escaping @MainActor (CampusUsage) -> Void = { _ in }
    ) async throws -> KeptUsage {
        let number = ClassroomUsageParser.dayNumber(of: day)
        let attempt = credentials.signIn
        try check(attempt)
        if reads.value.kept == nil {
            reads.set(Reads(kept: kept, siteStatus: reads.value.siteStatus), for: attempt)
        }
        if !force, let usage = freshUsage(number, isToday: isToday) { return usage }
        return try await oneAtATime {
            try check(attempt)
            if !force, let usage = freshUsage(number, isToday: isToday) { return usage }
            let usage: CampusUsage
            do {
                usage = try await attempt.isDemo
                    ? DemoClassrooms.usage(on: day)
                    : TransientRetry.run {
                        try await fetch(number, credentials: credentials, attempt: attempt, progress: progress)
                    }
                try check(attempt)
            } catch {
                noteFailure(error, for: attempt)
                throw error
            }
            let read = KeptUsage(usage: usage, fetchedAt: now())
            keep(read, on: number, for: attempt)
            return read
        }
    }

    func forget() {
        reads = SignInBound(empty: Reads())
    }

    private struct Reads {
        var kept: [Int: KeptUsage]?
        var siteStatus = ServerStatus.unknown
    }

    private var kept: [Int: KeptUsage] { reads.value.kept ?? files?.load() ?? [:] }

    private func keep(_ read: KeptUsage, on day: Int, for attempt: SignIn) {
        let today = ClassroomUsageParser.dayNumber(of: now())
        var kept = kept.filter { $0.key >= today }
        kept[day] = read
        reads.set(Reads(kept: kept, siteStatus: .ok), for: attempt)
        if !attempt.isDemo { files?.save(kept) }
    }

    private func noteFailure(_ error: any Error, for attempt: SignIn) {
        guard Self.isWorthLogging(error), (try? check(attempt)) != nil else { return }
        var updated = reads.value
        updated.siteStatus = .failed
        reads.set(updated, for: attempt)
    }

    private func check(_ attempt: SignIn) throws {
        guard attempt.isCurrent else { throw CancellationError() }
    }

    private func freshUsage(_ day: Int, isToday: Bool) -> KeptUsage? {
        guard let entry = kept[day] else { return nil }
        let freshness = isToday ? Self.todayFreshness : Self.laterFreshness
        return freshness.isFresh(storedAt: entry.fetchedAt, now: now()) ? entry : nil
    }

    private func fetch(
        _ day: Int, credentials: Credentials, attempt: SignIn, progress: @escaping @MainActor (CampusUsage) -> Void
    ) async throws -> CampusUsage {
        try check(attempt)
        let scope = ClassroomUsagePages.Scope(check: { try self.check(attempt) }, progress: progress)
        do {
            return try await pages.read(day, credentials: credentials, scope: scope)
        } catch ClassroomUsageError.unreadable {
            try check(attempt)
            NTUSTSessionManager.shared.dropServiceCookies(for: pages.queryURL)
            do {
                return try await pages.read(day, credentials: credentials, scope: scope)
            } catch {
                if Self.isWorthLogging(error) { logFailure(error) }
                throw error
            }
        }
    }

    nonisolated static func isWorthLogging(_ error: any Error) -> Bool {
        !AppLogger.isCancellation(error)
    }

    private func oneAtATime<T>(_ body: () async throws -> T) async throws -> T {
        if isFetching {
            await withCheckedContinuation { waiting.append($0) }
        } else {
            isFetching = true
        }
        defer {
            if waiting.isEmpty {
                isFetching = false
            } else {
                waiting.removeFirst().resume()
            }
        }
        try Task.checkCancellation()
        return try await body()
    }
}
