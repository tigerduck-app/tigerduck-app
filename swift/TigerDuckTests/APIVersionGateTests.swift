import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct APIVersionGateTests {
    private static let build = "4.3.0+140"

    @Test("app_version_retired waits for this build's version to be stored, asks again then, and counts only for requests sent after the first store")
    func versionRetiredWaitsForTheReport() {
        var reports = 0
        var askedAgain = 0
        var stored: [String] = []
        let gate = APIVersionGate(build: Self.build, reportedBuild: "4.2.2+139", storeReported: { stored.append($0) })
        gate.reportVersion = { reports += 1 }
        gate.askAgain = { askedAgain += 1 }
        let beforeReport = ContinuousClock.now

        gate.note(statusCode: 410, code: "app_version_retired", sentAt: beforeReport)
        gate.note(statusCode: 410, code: "app_version_retired", sentAt: beforeReport)
        #expect(!gate.isRetired)
        #expect(reports == 1)

        gate.versionReportStored()
        #expect(stored == [Self.build])
        #expect(askedAgain == 1)
        let afterReport = ContinuousClock.now
        gate.versionReportStored()
        gate.note(statusCode: 410, code: "app_version_retired", sentAt: beforeReport)
        #expect(!gate.isRetired)
        gate.note(statusCode: 410, code: "app_version_retired", sentAt: afterReport)
        #expect(gate.isRetired)
    }

    @Test("A build stored in an earlier launch, a retired API and an unreadable 410 latch at once; a report with nothing held back asks nothing")
    func latchesAtOnce() {
        let reported = APIVersionGate(build: Self.build, reportedBuild: Self.build, storeReported: { _ in })
        reported.note(statusCode: 410, code: "app_version_retired")
        #expect(reported.isRetired)

        for code in ["api_retired", nil] {
            let gate = APIVersionGate(build: Self.build, reportedBuild: nil, storeReported: { _ in })
            gate.note(statusCode: 410, code: code)
            #expect(gate.isRetired)
        }

        var askedAgain = 0
        let quiet = APIVersionGate(build: Self.build, reportedBuild: nil, storeReported: { _ in })
        quiet.askAgain = { askedAgain += 1 }
        quiet.versionReportStored()
        #expect(askedAgain == 0)
    }

    @Test("Only a device register the backend stored settles the gate; a busy or refused one does not")
    func theClientReportsThroughTheGate() async throws {
        let base = SettingsAPIStub.uniqueBaseURL()
        var stored: [String] = []
        let gate = APIVersionGate(build: Self.build, reportedBuild: nil, storeReported: { stored.append($0) })
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        let client = PushAPIClient(
            baseURLProvider: { base }, session: URLSession(configuration: config),
            authHeaderProvider: { "Bearer test" }, versionGate: gate
        )
        let register = PushAPI.DeviceRegisterRequest(
            client_device_id: "device-1", platform: "ios", device_class: nil, app_version: "4.3.0",
            os_version: nil, device_model: nil, locale: nil, push_token: nil, cloud_sync_enabled: nil,
            bulletin_push_enabled: nil, server_push_enabled: nil, device_secret: nil
        )
        let registerURL = base.appendingPathComponent("devices").appendingPathComponent("register")
        let revisionURL = base.appendingPathComponent("sync").appendingPathComponent("revision")
        let retired = Data(#"{"error": "app_version_retired", "message": "Update the app."}"#.utf8)

        for refused in [503, 422] {
            SettingsAPIStub.enqueue(.init(statusCode: refused, body: Data()), for: registerURL)
            await #expect(throws: PushAPIError.self) { _ = try await client.registerDevice(register, for: testSignIn) }
        }
        SettingsAPIStub.enqueue(.init(statusCode: 410, body: retired), for: revisionURL)
        await #expect(throws: PushAPIError.self) { _ = try await client.fetchRevision(for: testSignIn) }
        #expect(!gate.isRetired)
        #expect(stored.isEmpty)

        SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(#"{"device_id": "d"}"#.utf8)), for: registerURL)
        _ = try await client.registerDevice(register, for: testSignIn)
        #expect(stored == [Self.build])
        SettingsAPIStub.enqueue(.init(statusCode: 410, body: retired), for: revisionURL)
        await #expect(throws: PushAPIError.self) { _ = try await client.fetchRevision(for: testSignIn) }
        #expect(gate.isRetired)
    }
}
