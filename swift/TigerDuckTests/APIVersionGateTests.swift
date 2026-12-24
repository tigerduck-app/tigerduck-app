import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct APIVersionGateTests {
    private static let build = "4.3.0+140"
    private static let ours = AppConstants.productionPushServerURL
    private static let another = URL(string: "https://backend.example/v4")!

    private static func reported(
        backendInUse: URL = ours, onChange: @escaping (Bool) -> Void = { _ in }
    ) -> APIVersionGate {
        APIVersionGate(
            build: build, reportedBuild: build, storeReported: { _ in }, backendInUse: { backendInUse }, onChange: onChange
        )
    }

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

    @Test("A minimum above this version and a retired version block the app until an answer says otherwise; a retired API blocks it for good")
    func aMinimumCanBeTakenBack() throws {
        var changes: [Bool] = []
        let gate = Self.reported { changes.append($0) }
        let version = try #require(AppVersion("4.3.0"))
        func note(_ minimum: String?) { gate.note(.init(apple: minimum), from: Self.ours, version: version) }

        note("4.3")
        #expect(!gate.isRetired)
        note("4.3.1")
        #expect(gate.blocksApp && changes.last == true)
        note(nil)
        #expect(!gate.isRetired && changes.last == false)

        gate.note(statusCode: 410, code: "app_version_retired", from: Self.ours)
        gate.note(nil, from: Self.ours, version: version)
        #expect(gate.blocksApp, "a backend without the field takes nothing back")
        note(nil)
        #expect(!gate.isRetired)

        gate.note(statusCode: 410, code: "api_retired", from: Self.ours)
        note(nil)
        #expect(gate.blocksApp && changes.last == true)
    }

    @Test("A backend the user entered and a 410 without a code ask for the update and leave the app open")
    func anUnconfirmedRefusalBlocksNothing() throws {
        let refused = Self.reported(), outdated = Self.reported(), withoutCode = Self.reported()

        refused.note(statusCode: 410, code: "app_version_retired", from: Self.another)
        outdated.note(.init(apple: "4.3.1"), from: Self.another, version: try #require(AppVersion("4.3.0")))
        withoutCode.note(statusCode: 410, from: Self.ours)

        for gate in [refused, outdated, withoutCode] { #expect(gate.isRetired && !gate.blocksApp) }
        withoutCode.note(statusCode: 410, code: "app_version_retired", from: Self.ours)
        #expect(withoutCode.blocksApp)
    }

    @Test("Our backend refusing the session a sign-out left there does not block an app that uses another one", arguments: APIVersionGate.retiringCodes)
    func aSessionLeftBehindBlocksNothing(code: String) {
        let gate = Self.reported(backendInUse: Self.another)

        gate.note(statusCode: 410, code: code, from: Self.ours)

        #expect(gate.isRetired && !gate.blocksApp)
    }

    @Test("Only a device register the backend stored settles the gate; a busy or refused one does not")
    func theClientReportsThroughTheGate() async throws {
        let base = Self.ours.appending(path: UUID().uuidString)
        var stored: [String] = []
        let gate = APIVersionGate(
            build: Self.build, reportedBuild: nil, storeReported: { stored.append($0) }, backendInUse: { Self.ours }
        )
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
        #expect(gate.blocksApp)
    }
}
