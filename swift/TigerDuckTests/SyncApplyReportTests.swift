import Foundation
import Testing
@testable import TigerDuck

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

        try await SyncApplyReport.post(failure: nil, via: Self.client(baseURL: baseURL), for: testSignIn)

        let sent = try Self.sentBody(to: url)
        #expect(sent["result"] as? String == "applied")
        #expect(sent["code"] == nil)
    }

    @Test("a failed answer is reported with its code")
    func aFailedAnswerHasItsCode() async throws {
        let baseURL = SettingsAPIStub.uniqueBaseURL()
        let url = baseURL.appendingPathComponent("sync/applied")
        SettingsAPIStub.enqueue(.init(statusCode: 204, body: Data()), for: url)

        try await SyncApplyReport.post(failure: "decode", via: Self.client(baseURL: baseURL), for: testSignIn)

        let sent = try Self.sentBody(to: url)
        #expect(sent["result"] as? String == "failed")
        #expect(sent["code"] as? String == "decode")
    }

    @Test("an unreadable answer, or a failure applying a read one other than a lost connection, is reported")
    func onlyAFailureAfterReadingIsReported() {
        let unreachable = URLError(.notConnectedToInternet)
        let unreadable = PushAPIError.decodingFailed(URLError(.cannotDecodeContentData))

        #expect(SyncApplyReport.code(of: unreachable, afterRead: false) == nil)
        #expect(SyncApplyReport.code(of: unreachable, afterRead: true) == nil)
        #expect(SyncApplyReport.code(of: CocoaError(.fileWriteUnknown), afterRead: true) == "apply")
        #expect(SyncApplyReport.code(of: unreadable, afterRead: false) == "decode")
    }

    @Test("the same result is sent again only after ten minutes, a changed one at once")
    func anUnchangedResultWaits() {
        let start = Date(timeIntervalSince1970: 1_796_000_000)
        let last = SyncApplyReport.Sent(code: "apply", at: start)
        let soon = start.addingTimeInterval(SyncApplyReport.repeatAfter - 1)

        #expect(SyncApplyReport.repeats(last, code: "apply", at: soon))
        #expect(!SyncApplyReport.repeats(last, code: "apply", at: start.addingTimeInterval(SyncApplyReport.repeatAfter)))
        #expect(!SyncApplyReport.repeats(last, code: nil, at: soon))
        #expect(!SyncApplyReport.repeats(nil, code: "apply", at: soon))
    }
}
