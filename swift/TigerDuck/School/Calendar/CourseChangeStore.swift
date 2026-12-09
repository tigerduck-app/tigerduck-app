import Defaults
import Foundation

@MainActor
@Observable
final class CourseChangeStore: AccountScoped {
    static let shared = CourseChangeStore()

    private(set) var revision = 0

    private struct Asked: Equatable {
        let signIn: SignIn
        let list: CourseChangeList
    }

    private struct Query: Encodable {
        let term: String
        let kinds = ["assessment", "online"]
        let courses: [String]
        let version: String?
    }

    private struct Answer: Decodable {
        let version: String
        let unchanged: Bool
    }

    private let backend: BackendClient
    private let hasCompletedOnboarding: () -> Bool
    private let list: @MainActor () -> CourseChangeList
    private var refreshing: (asked: Asked, task: Task<Bool, Never>)?
    private var requestNumber = 0

    init(
        session: URLSession = .shared,
        baseURL: @escaping @Sendable () -> URL = { PushServerConfig.resolveServerURL() },
        auth: BackendAuth = .account,
        hasCompletedOnboarding: @escaping () -> Bool = { Defaults[.hasCompletedOnboarding] },
        list: @escaping @MainActor () -> CourseChangeList = { .current() }
    ) {
        self.backend = BackendClient(baseURL: baseURL, session: session, auth: auth)
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.list = list
    }

    /// Asks for the changes of the courses the list holds now. A request already out for the
    /// same sign-in, term and courses is joined; one for another stores nothing.
    @discardableResult
    func refresh(for signIn: SignIn) async -> Bool {
        guard hasCompletedOnboarding(), !signIn.isDemo else { return false }
        let asked = Asked(signIn: signIn, list: list())
        if let refreshing, refreshing.asked == asked { return await refreshing.task.value }
        dropRequest()
        let requestNumber = requestNumber
        let task = Task<Bool, Never> { [weak self] in
            guard let self else { return false }
            let changed = await self.ask(asked, requestNumber: requestNumber)
            if self.requestNumber == requestNumber { self.refreshing = nil }
            return changed
        }
        refreshing = (asked, task)
        return await task.value
    }

    func listChanged(for signIn: SignIn) async {
        guard list().key != Defaults[.courseChangesList] else { return }
        await refresh(for: signIn)
    }

    func endpointDidChange(for signIn: SignIn) {
        replaceFeed(Data(), for: signIn)
        Task { await refresh(for: signIn) }
    }

    /// Takes `feed` in place of the stored copy, as the demo account's feed, which no server sends;
    /// an empty one drops the copy. A refresh already under way then stores nothing, and the next
    /// is answered in full.
    func replaceFeed(_ feed: Data, for signIn: SignIn) {
        guard signIn.isCurrent else { return }
        dropRequest()
        Defaults[.courseChangesVersion, for: signIn] = ""
        Defaults[.courseChangesList, for: signIn] = ""
        guard feed != Defaults[.courseChanges] else { return }
        Defaults[.courseChanges, for: signIn] = feed
        revision &+= 1
    }

    static func forgetAccount(in storage: AccountStorage) {
        Defaults.reset(.courseChanges, .courseChangesList, .courseChangesVersion)
        shared.dropRequest()
        shared.revision &+= 1
    }

    private func dropRequest() {
        requestNumber += 1
        refreshing?.task.cancel()
        refreshing = nil
    }

    private var heldVersion: String? {
        let version = Defaults[.courseChangesVersion]
        guard !version.isEmpty, (try? CourseChanges(json: Defaults[.courseChanges])) != nil else { return nil }
        return version
    }

    private func ask(_ asked: Asked, requestNumber: Int) async -> Bool {
        let version = Defaults[.courseChangesList] == asked.list.key ? heldVersion : nil
        do {
            let request = try BackendRequest("POST", "calendar", "course-changes")
                .json(Query(term: asked.list.term, courses: asked.list.courses, version: version))
                .sent(for: asked.signIn)
            let reply = try await backend.send(request)
            let answer = try reply.decoded(Answer.self)
            guard requestNumber == self.requestNumber, asked.signIn.isCurrent, asked.list == list(), !answer.unchanged else {
                return false
            }
            let parsed = try CourseChanges(json: reply.data)
            let changed = parsed != CourseChanges.cached
            Defaults[.courseChanges, for: asked.signIn] = reply.data
            Defaults[.courseChangesVersion, for: asked.signIn] = answer.version
            Defaults[.courseChangesList, for: asked.signIn] = asked.list.key
            if changed { revision &+= 1 }
            return changed
        } catch PushAPIError.httpStatus, PushAPIError.notSignedIn {
            return false
        } catch {
            if !AppLogger.isCancellation(error) {
                AppLogger.captureError(error, context: ["service": "courseChangesRefresh"])
            }
            return false
        }
    }
}
