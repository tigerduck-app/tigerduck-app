import Foundation
import Testing
@testable import TigerDuck

/// The report of a sync answer applied or not (`POST /v4/sync/applied`).
@Suite("Sync apply report")
struct SyncApplyReportTests {
    private static func client(baseURL: URL) -> PushAPIClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        return PushAPIClient(
            baseURLProvider: { baseURL },
            session: URLSession(configuration: config),
            authHeaderProvider: { "Bearer test" }
        )
    }

    private static func sentBody(to url: URL) throws -> [String: Any] {
        let request = try #require(SettingsAPIStub.requests(for: url).first)
        let body = try #require(SettingsAPIStub.bodyData(from: request))
        return try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    @Test("an applied answer is reported without a code")
    func anAppliedAnswerHasNoCode() async throws {
        let baseURL = SettingsAPIStub.uniqueBaseURL()
        let url = baseURL.appendingPathComponent("sync/applied")
        SettingsAPIStub.enqueue(.init(statusCode: 204, body: Data()), for: url)

        try await Self.client(baseURL: baseURL).reportSyncApplied(failure: nil, for: testSignIn)

        let sent = try Self.sentBody(to: url)
        #expect(sent["result"] as? String == "applied")
        #expect(sent["code"] == nil)
    }

    @Test("a failed answer is reported with its code")
    func aFailedAnswerHasItsCode() async throws {
        let baseURL = SettingsAPIStub.uniqueBaseURL()
        let url = baseURL.appendingPathComponent("sync/applied")
        SettingsAPIStub.enqueue(.init(statusCode: 204, body: Data()), for: url)

        try await Self.client(baseURL: baseURL).reportSyncApplied(failure: "decode", for: testSignIn)

        let sent = try Self.sentBody(to: url)
        #expect(sent["result"] as? String == "failed")
        #expect(sent["code"] as? String == "decode")
    }

    @Test("only a failure after the answer was read, or an unreadable answer, is reported")
    func onlyAFailureAfterReadingIsReported() {
        let unreachable = URLError(.notConnectedToInternet)
        let unreadable = PushAPIError.decodingFailed(URLError(.cannotDecodeContentData))

        #expect(SyncApplyReport.code(of: unreachable, afterRead: false) == nil)
        #expect(SyncApplyReport.code(of: unreachable, afterRead: true) == "apply")
        #expect(SyncApplyReport.code(of: unreadable, afterRead: false) == "decode")
    }
}
