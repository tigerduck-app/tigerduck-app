import Foundation

enum FeatureFlag: String {
    case moodleReports = "moodle_reports"
    case backgroundCache = "background_cache"

    private nonisolated struct Answer: Decodable, Sendable {
        let flags: [String: Bool]
    }

    private struct Asked: Hashable {
        let signIn: SignIn
        let server: URL
    }

    @MainActor private static let answers = SharedAnswers<Asked, [String: Bool]>()

    func isOn(for signIn: SignIn, client: BackendClient = BackendClient(auth: .account)) async throws -> Bool {
        try await Self.answers.answer(
            for: Asked(signIn: signIn, server: client.baseURL()), under: FreshnessPolicy(lifetime: 30 * 60)
        ) {
            try await client.send(BackendRequest("GET", "me", "flags").sent(for: signIn), as: Answer.self).flags
        }[rawValue] == true
    }
}
