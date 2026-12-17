import Defaults
import Foundation
import os

/// The rules the evaluation pages are read by: the backend's latest, else the copy it sent last,
/// else the app's own.
enum CourseEvaluationRulesStore {
    nonisolated struct Copy: Codable, Equatable, Sendable {
        let rules: CourseEvaluationRules
        let etag: String?
    }

    private static var running: Task<Void, Never>?
    private static var endpoint = 0
    private static var loaded: (rules: CourseEvaluationRules, etag: String?)?

    /// Decoded once per stored copy: pages read it on every render.
    static var current: (rules: CourseEvaluationRules, etag: String?) {
        if let loaded { return loaded }
        let copy = Defaults[.courseEvaluationRules].flatMap { $0.rules.isUsable ? $0 : nil }
        let current = (rules: copy?.rules ?? .builtIn, etag: copy?.etag)
        loaded = current
        return current
    }

    /// The only writer of the stored copy, so `current` never serves one it replaced.
    static func save(_ copy: Copy?) {
        Defaults[.courseEvaluationRules] = copy
        loaded = nil
    }

    /// Another backend's copy and its ETag are not this one's, nor a fetch still waiting on it.
    static func endpointDidChange() {
        endpoint += 1
        running = nil
        save(nil)
    }

    /// Asks the backend whether its rules changed. Any failure keeps the rules there are, so a page
    /// waits at most the request's timeout for them.
    static func refresh(client: BackendClient = BackendClient(session: .shared)) async {
        if let running { return await running.value }
        let task = Task { await fetch(client: client) }
        running = task
        await task.value
        if running == task { running = nil }
    }

    private static func fetch(client: BackendClient) async {
        var request = BackendRequest("GET", "course-evaluations", "rules")
        request.authenticated = false
        request.timeout = 5
        let asked = endpoint
        do {
            guard let answer = try await client.revalidate(request, etag: current.etag) else { return }
            let rules = try JSONDecoder().decode(CourseEvaluationRules.self, from: answer.copy.body)
            guard rules.isUsable, endpoint == asked else { return }
            save(Copy(rules: rules, etag: answer.copy.etag))
        } catch {
            AppLogger.network.info("course evaluation rules fetch failed: \(error, privacy: .private)")
        }
    }
}
