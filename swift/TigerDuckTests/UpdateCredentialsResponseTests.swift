import Foundation
import Testing
@testable import TigerDuck

struct UpdateCredentialsResponseTests {
    @Test("a token the backend took is a success, whether or not it asked Moodle", arguments: [
        #"{"updated": true, "verified": false}"#,
        #"{"updated": true, "verified": true}"#,
        #"{"updated": true}"#,
    ])
    func taken(_ answer: String) async throws {
        let base = SettingsAPIStub.uniqueBaseURL()
        SettingsAPIStub.enqueue(
            .init(statusCode: 200, body: Data(answer.utf8)), for: base.appendingPathComponent("auth/credentials")
        )
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        let client = PushAPIClient(
            baseURLProvider: { base }, session: URLSession(configuration: config), authHeaderProvider: { "Bearer A0" }
        )

        let response = try await client.updateCredentials(moodleToken: "t0k3n", moodlePrivateToken: nil, for: testSignIn)

        #expect(response.updated)
    }
}
