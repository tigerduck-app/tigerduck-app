import Defaults
import Foundation
import Testing
@testable import TigerDuck

@Suite("Device report fields")
struct DeviceReportFieldsTests {
    private static func requests(baseURL: URL, permission: String?) -> PushDeviceRequests {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        var requests = PushDeviceRequests(
            identity: PushIdentity(uuid: "test-device", secret: nil),
            apiClient: PushAPIClient(
                baseURLProvider: { baseURL },
                session: URLSession(configuration: config),
                authHeaderProvider: { "Bearer test" }
            ),
            signIns: testSignIns,
            bundleId: "org.ntust.app.TigerDuck",
            attrsType: "TigerDuckActivityAttributes",
            apnsEnv: "development",
            deviceClass: "iphone"
        )
        requests.notificationPermission = { permission }
        return requests
    }

    private static func sentBodies(to url: URL) throws -> [[String: Any]] {
        try SettingsAPIStub.requests(for: url).map { request in
            let body = try #require(SettingsAPIStub.bodyData(from: request))
            return try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        }
    }

    private static let preferences = """
        {"device_id":"server-device","server_push_enabled":true,"sync_courses":true,"sync_course_colors":true,\
        "sync_course_names":true,"sync_assignments":true,"sync_assignment_reminders":true,"sync_live_activity":true,\
        "cloud_sync_enabled":true,"bulletin_push_enabled":true}
        """

    private static func withReportedPermission(_ reported: String?, _ body: () async throws -> Void) async rethrows {
        try await withExclusiveRealDefaults {
            let saved = Defaults[.notificationPermissionReported]
            defer { Defaults[.notificationPermissionReported] = saved }
            Defaults[.notificationPermissionReported] = reported
            try await body()
        }
    }

    @Test("a registration carries the build, the permission and every icon the app ships")
    func aRegistrationCarriesTheReportFields() async throws {
        try await Self.withReportedPermission(nil) {
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let url = baseURL.appendingPathComponent("devices/register")
            SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(#"{"device_id":"d","push_token_id":1}"#.utf8)), for: url)
            let requests = Self.requests(baseURL: baseURL, permission: "provisional")

            try await requests.register(requests.pushTokens(device: "abcdef", pts: nil))

            let sent = try #require(try Self.sentBodies(to: url).first)
            #expect(sent["app_build"] as? String == (try #require(AppVersion.bundleBuild)))
            #expect(sent["notification_permission"] as? String == "provisional")
            #expect(sent["app_icons"] as? [String] == AppIcon.allCases.map(\.rawValue))
            #expect(sent["pen_pal_push_enabled"] as? Bool == Defaults[.penPalPushEnabled])
            #expect(Defaults[.notificationPermissionReported] == "provisional")
        }
    }

    @Test("a permission the app has not asked for yet is left out")
    func anUnaskedPermissionIsLeftOut() async throws {
        try await Self.withReportedPermission(nil) {
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let url = baseURL.appendingPathComponent("devices/register")
            SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(#"{"device_id":"d","push_token_id":1}"#.utf8)), for: url)
            let requests = Self.requests(baseURL: baseURL, permission: nil)

            try await requests.register(requests.pushTokens(device: "abcdef", pts: nil))

            let sent = try #require(try Self.sentBodies(to: url).first)
            #expect(sent["notification_permission"] == nil)
            #expect(Defaults[.notificationPermissionReported] == NotificationPermissionReport.notAsked)
        }
    }

    @Test("after a register that carried no permission, a return to the app sends the first one known")
    func theFirstKnownPermissionIsSent() async throws {
        try await Self.withReportedPermission(NotificationPermissionReport.notAsked) {
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let url = baseURL.appendingPathComponent("devices/test-device/preferences")
            SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(Self.preferences.utf8)), for: url)
            let requests = Self.requests(baseURL: baseURL, permission: "allowed")

            await NotificationPermissionReport.sendIfChanged(by: requests, for: testSignIn)

            let sent = try Self.sentBodies(to: url)
            #expect(sent.first?["notification_permission"] as? String == "allowed")
            #expect(Defaults[.notificationPermissionReported] == "allowed")
        }
    }

    @Test("a changed permission is sent once, and an unchanged one not at all")
    func aChangedPermissionIsSentOnce() async throws {
        try await Self.withReportedPermission("allowed") {
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let url = baseURL.appendingPathComponent("devices/test-device/preferences")
            SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(Self.preferences.utf8)), for: url)
            let requests = Self.requests(baseURL: baseURL, permission: "denied")

            await NotificationPermissionReport.sendIfChanged(by: requests, for: testSignIn)
            await NotificationPermissionReport.sendIfChanged(by: requests, for: testSignIn)

            let sent = try Self.sentBodies(to: url)
            #expect(sent.count == 1)
            #expect(sent.first?["notification_permission"] as? String == "denied")
            #expect(sent.first?.count == 1)
            #expect(Defaults[.notificationPermissionReported] == "denied")
        }
    }

    @Test("before a register has carried a permission, a return to the app sends none")
    func noReportBeforeARegister() async throws {
        try await Self.withReportedPermission(nil) {
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let url = baseURL.appendingPathComponent("devices/test-device/preferences")
            let requests = Self.requests(baseURL: baseURL, permission: "allowed")

            await NotificationPermissionReport.sendIfChanged(by: requests, for: testSignIn)

            #expect(SettingsAPIStub.requests(for: url).isEmpty)
        }
    }

    @Test("a sign-in carries the build beside the version")
    func aSignInCarriesTheBuild() throws {
        let requests = AuthRequests(
            baseURL: { URL(string: "https://example.invalid/v4")! }, deviceUUID: { "test-device" },
            backend: BackendClient(baseURL: { URL(string: "https://example.invalid/v4")! }, session: .shared),
            refreshTimeout: 1
        )

        let request = try requests.login(
            studentId: "B11000000", moodleToken: nil, moodlePrivateToken: nil, platform: "ios",
            to: URL(string: "https://example.invalid/v4")!
        )

        let body = try #require(request.body)
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        let device = try #require(json["device_info"] as? [String: Any])
        #expect(device["app_build"] as? String == (try #require(AppVersion.bundleBuild)))
        #expect(device["app_version"] as? String == AppVersion.bundleShortVersion)
        #expect(request.reportsVersion)
    }
}
