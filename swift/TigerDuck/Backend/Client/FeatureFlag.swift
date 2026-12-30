import Foundation

/// A rollout an operator opens on the portal for a share of the students.
enum FeatureFlag: String {
    case moodleReports = "moodle_reports"
    case backgroundCache = "background_cache"

    private nonisolated struct Answer: Decodable, Sendable {
        let flags: [String: Bool]
    }

    func isOn(for signIn: SignIn, client: BackendClient = BackendClient(auth: .account)) async throws -> Bool {
        try await client.send(BackendRequest("GET", "me", "flags").sent(for: signIn), as: Answer.self).flags[rawValue] == true
    }
}
