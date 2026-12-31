import Defaults
import Foundation
import Testing
import os
@testable import TigerDuck

@Suite("Push device registration")
@MainActor
struct PushRegistrationServiceTests {

    #if os(iOS)
    private static func relay(
        to service: PushRegistrationService,
        holding token: OSAllocatedUnfairLock<Data?>,
        isEnabled: Bool = true
    ) -> PushTokenRelay {
        PushTokenRelay(registration: service, source: .init(
            isEnabled: { isEnabled }, waitUntilEnabled: {},
            heldToken: { token.withLock { $0 } }, eachUpdate: { _ in }
        ))
    }

    private static func registeredService(_ baseURL: URL) async -> PushRegistrationService {
        let service = makeService(baseURL: baseURL)
        expectAttempt(baseURL, registrations: 1)
        await service.update(deviceToken: Data([0x01, 0x02]))
        await service.awaitPendingRegistration()
        return service
    }

    private static func sentPushToStartTokens(_ baseURL: URL) throws -> [String] {
        try sentRegistrations(baseURL).filter { tokenKind($0) == "push_to_start" }
            .compactMap { ($0["push_token"] as? [String: Any])?["token_value"] as? String }
    }

    @Test("a start sends the push-to-start token the system holds though it reports no change")
    func startSendsTheHeldPushToStartToken() async throws {
        let baseURL = SettingsAPIStub.uniqueBaseURL()
        let service = await Self.registeredService(baseURL)

        Self.expectAttempt(baseURL, registrations: 2)
        let relay = Self.relay(to: service, holding: .init(initialState: Data([0xA1, 0xB2])))
        relay.start()
        await relay.task?.value
        await service.awaitPendingRegistration()

        #expect(try Self.sentPushToStartTokens(baseURL) == ["a1b2"])
    }

    @Test("a return to the app sends a token the system held none of at the start")
    func aReturnSendsATokenHeldSince() async throws {
        let baseURL = SettingsAPIStub.uniqueBaseURL()
        let service = await Self.registeredService(baseURL)
        let held = OSAllocatedUnfairLock<Data?>(initialState: nil)
        let relay = Self.relay(to: service, holding: held)
        relay.start()
        await relay.task?.value
        #expect(relay.relayHeldToken() == nil)

        Self.expectAttempt(baseURL, registrations: 2)
        held.withLock { $0 = Data([0xA1, 0xB2]) }
        await relay.relayHeldToken()?.value
        await service.awaitPendingRegistration()

        #expect(try Self.sentPushToStartTokens(baseURL) == ["a1b2"])
    }

    @Test("a relay that is stopped, or has Live Activities off, sends no held token")
    func aRelayNotRunningSendsNoHeldToken() async throws {
        let baseURL = SettingsAPIStub.uniqueBaseURL()
        let service = await Self.registeredService(baseURL)
        let held = OSAllocatedUnfairLock<Data?>(initialState: Data([0xA1, 0xB2]))

        let off = Self.relay(to: service, holding: held, isEnabled: false)
        off.start()
        await off.task?.value
        #expect(off.relayHeldToken() == nil)

        let stopped = Self.relay(to: service, holding: .init(initialState: nil))
        stopped.start()
        await stopped.task?.value
        stopped.stop()
        #expect(stopped.relayHeldToken() == nil)

        await service.awaitPendingRegistration()
        #expect(try Self.sentPushToStartTokens(baseURL).isEmpty)
    }

    @Test("an iPhone without a push token reports its version with no token and leaves the push status")
    func aTokenlessVersionReportLeavesThePushStatus() async throws {
        try await withExclusiveRealDefaults {
            let saved = (
                Defaults[.notificationPermissionReported], Defaults[.versionReportedBuild], Defaults[.syncPreferencesPushPending]
            )
            defer {
                Defaults[.notificationPermissionReported] = saved.0
                Defaults[.versionReportedBuild] = saved.1
                Defaults[.syncPreferencesPushPending] = saved.2
            }
            Defaults[.syncPreferencesPushPending] = false
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let service = Self.makeService(baseURL: baseURL)
            SettingsAPIStub.enqueue(.init(statusCode: 503, body: Data("{}".utf8)), for: Self.registerURL(baseURL))
            await DeviceRegistration.reportVersion(on: service)
            SettingsAPIStub.enqueue(
                .init(statusCode: 200, body: Data(#"{"device_id":"server-device","push_token_id":1}"#.utf8)),
                for: Self.registerURL(baseURL)
            )
            await DeviceRegistration.reportVersion(on: service)

            let sent = try Self.sentRegistrations(baseURL)
            #expect(sent.count == 2)
            #expect(sent.allSatisfy { $0["push_token"] == nil || $0["push_token"] is NSNull })
            let snapshot = await service.snapshot()
            #expect(snapshot.lastError == nil)
            #expect(snapshot.lastRegisteredAt == nil)
        }
    }
    #endif

    private static func makeService(
        baseURL: URL,
        debounces: OSAllocatedUnfairLock<[Duration]> = .init(initialState: []),
        retries: OSAllocatedUnfairLock<[Duration]> = .init(initialState: []),
        authHeader: @escaping @Sendable () async -> String? = { "Bearer test" },
        signIns: SignInSeries = testSignIns
    ) -> PushRegistrationService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        return PushRegistrationService(
            identity: PushIdentity(uuid: "test-device"),
            apiClient: PushAPIClient(
                baseURLProvider: { baseURL },
                session: URLSession(configuration: config),
                authHeaderProvider: authHeader,
                signIns: signIns
            ),
            signIns: signIns,
            deviceClass: "iphone",
            debounceSleep: { window in debounces.withLock { $0.append(window) } },
            retrySleep: { delay in retries.withLock { $0.append(delay) } }
        )
    }

    private static func registerURL(_ baseURL: URL) -> URL {
        baseURL.appendingPathComponent("devices/register")
    }

    private static func announceURL(_ baseURL: URL) -> URL {
        baseURL.appendingPathComponent("devices/anonymous")
    }

    private static func preferencesURL(_ baseURL: URL) -> URL {
        baseURL.appendingPathComponent("devices/test-device/preferences")
    }

    private static func preferencesBody(bulletinPushEnabled: Bool?, penPalPushEnabled: Bool? = nil) -> Data {
        let echo = [("bulletin", bulletinPushEnabled), ("pen_pal", penPalPushEnabled)]
            .compactMap { name, value in value.map { ",\n  \"\(name)_push_enabled\": \($0)" } }.joined()
        return Data("""
        {
          "device_id": "server-device",
          "server_push_enabled": true,
          "sync_courses": true,
          "sync_course_colors": true,
          "sync_course_names": true,
          "sync_assignments": true,
          "sync_assignment_reminders": true,
          "sync_live_activity": true,
          "cloud_sync_enabled": true\(echo)
        }
        """.utf8)
    }

    private static func activityToken(_ scenario: LiveActivityScenarioKind, id: String) -> LiveActivityUpdateTokenRegistration {
        LiveActivityUpdateTokenRegistration(activityId: id, updateTokenHex: "abcd", snapshot: LiveActivitySnapshot(
            scenario: scenario, title: "Course", subtitle: "09:10", locationText: nil, instructor: nil,
            countdownTarget: nil, progressStart: nil, accentHex: 0, deepLink: nil, sourceId: "c_1"
        ))
    }

    private static func expectAttempt(_ baseURL: URL, registrations: Int) {
        SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data("{}".utf8)), for: announceURL(baseURL))
        for _ in 0..<registrations {
            SettingsAPIStub.enqueue(
                .init(statusCode: 200, body: Data(#"{"device_id":"server-device","push_token_id":1}"#.utf8)),
                for: registerURL(baseURL)
            )
        }
    }

    private static func expectRefusedAttempt(_ baseURL: URL) {
        SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data("{}".utf8)), for: announceURL(baseURL))
        SettingsAPIStub.enqueue(
            .init(statusCode: 401, body: Data(#"{"error":"session_revoked","message":"session_revoked"}"#.utf8)),
            for: registerURL(baseURL)
        )
    }

    private static func registerUntilGivenUp(
        _ service: PushRegistrationService,
        baseURL: URL,
        retries: OSAllocatedUnfairLock<[Duration]>
    ) async throws {
        for _ in 0..<4 { expectRefusedAttempt(baseURL) }
        await service.update(deviceToken: Data([0xAB, 0xCD, 0xEF]))
        await service.awaitPendingRegistration()
        try #require(retries.withLock { $0 } == [.seconds(30), .seconds(90), .seconds(270)])
        let snapshot = await service.snapshot()
        try #require(snapshot.lastError != nil)
        try #require(snapshot.lastRegisteredAt == nil)
    }

    private static func sentRegistrations(_ baseURL: URL) throws -> [[String: Any]] {
        try SettingsAPIStub.requests(for: registerURL(baseURL)).map { request in
            let body = try #require(SettingsAPIStub.bodyData(from: request))
            return try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        }
    }

    private static func tokenKind(_ registration: [String: Any]) -> String? {
        (registration["push_token"] as? [String: Any])?["token_kind"] as? String
    }

    private static func withPinnedDeliveryPreferences(
        _ body: () async throws -> Void
    ) async rethrows {
        try await withExclusiveRealDefaults {
            let savedBulletin = Defaults[.bulletinPushEnabled]
            let savedOptOut = Defaults[.serverPushUserOptOut]
            defer {
                Defaults[.bulletinPushEnabled] = savedBulletin
                Defaults[.serverPushUserOptOut] = savedOptOut
            }
            Defaults[.bulletinPushEnabled] = false
            Defaults[.serverPushUserOptOut] = true
            try await body()
        }
    }

    private static func withBulletinPreference(
        startingAt start: Bool,
        _ body: () async throws -> Void
    ) async rethrows {
        try await withExclusiveRealDefaults {
            let saved = Defaults[.bulletinPushEnabled]
            defer { Defaults[.bulletinPushEnabled] = saved }
            Defaults[.bulletinPushEnabled] = start
            try await body()
        }
    }

    private static func withSyncPreferences(
        _ body: () async throws -> Void
    ) async rethrows {
        try await withExclusiveRealDefaults {
            let saved = (
                Defaults[.syncCourses],
                Defaults[.syncAssignments],
                Defaults[.syncPreferencesPushPending],
                Defaults[.cloudSyncEnabled]
            )
            defer {
                Defaults[.syncCourses] = saved.0
                Defaults[.syncAssignments] = saved.1
                Defaults[.syncPreferencesPushPending] = saved.2
                Defaults[.cloudSyncEnabled, for: testSignIn] = saved.3
            }
            try await body()
        }
    }

    @Test("a push token that arrives for the demo account registers nothing, and nothing retries")
    func aDemoTokenRegistersNothing() async {
        let baseURL = SettingsAPIStub.uniqueBaseURL()
        let retries = OSAllocatedUnfairLock<[Duration]>(initialState: [])
        let signIns = SignInSeries()
        signIns.startDemo()
        let service = Self.makeService(baseURL: baseURL, retries: retries, signIns: signIns)

        await service.update(deviceToken: Data([0xAB, 0xCD, 0xEF]))
        await service.awaitPendingRegistration()

        #expect(SettingsAPIStub.requests(under: baseURL).isEmpty)
        #expect(retries.withLock { $0 }.isEmpty)
    }

    @Test("a Live Activity token of the demo account is not sent for the account that signs in after it")
    func aDemoActivityTokenIsNotKept() async {
        let baseURL = SettingsAPIStub.uniqueBaseURL()
        let signIns = SignInSeries()
        signIns.startDemo()
        let service = Self.makeService(baseURL: baseURL, signIns: signIns)

        await service.registerLiveActivityUpdateToken(Self.activityToken(.inClass, id: "demo-activity"))
        signIns.end()
        Self.expectAttempt(baseURL, registrations: 1)
        await service.update(deviceToken: Data([0xAB, 0xCD, 0xEF]))
        await service.awaitPendingRegistration()

        #expect(SettingsAPIStub.requests(for: Self.registerURL(baseURL)).count == 1)
        #expect(SettingsAPIStub.requests(for: baseURL.appendingPathComponent("live-activities/register")).isEmpty)
    }

    @Test("a Live Activity token the backend did not take is not sent again once its content no longer syncs")
    func aHeldActivityTokenFollowsTheSwitches() async throws {
        try await Self.withSyncPreferences {
            Defaults[.cloudSyncEnabled, for: testSignIn] = true
            Defaults[.syncCourses] = true
            Defaults[.syncAssignments] = true
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let service = Self.makeService(baseURL: baseURL)
            Self.expectAttempt(baseURL, registrations: 1)
            await service.update(deviceToken: Data([0xAB, 0xCD, 0xEF]))
            await service.awaitPendingRegistration()
            func sent() -> Int {
                SettingsAPIStub.requests(for: baseURL.appendingPathComponent("live-activities/register")).count
            }

            await service.registerLiveActivityUpdateToken(Self.activityToken(.assignmentUrgent, id: "assignment"))
            await service.registerLiveActivityUpdateToken(Self.activityToken(.inClass, id: "class"))
            #expect(sent() == 2)

            Defaults[.syncAssignments] = false
            await ActivityTokenRegistration.flushPending(on: service)
            #expect(sent() == 3)
            Defaults[.syncCourses] = false
            await ActivityTokenRegistration.flushPending(on: service)
            #expect(sent() == 3)
            #expect(await service.activities.pending.isEmpty)
        }
    }

    @Test("Live Activity tokens still waiting in a resend are not sent once their account signed out")
    func aResendStopsAtASignOut() async throws {
        try await Self.withSyncPreferences {
            Defaults[.cloudSyncEnabled, for: testSignIn] = true
            Defaults[.syncCourses] = true
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let url = baseURL.appendingPathComponent("live-activities/register")
            let service = Self.makeService(baseURL: baseURL)
            for id in ["first", "second"] {
                await service.registerLiveActivityUpdateToken(Self.activityToken(.inClass, id: id))
            }
            await service.awaitPendingRegistration()
            let held = SettingsAPIStub.ReplyGate()
            SettingsAPIStub.enqueue(.init(statusCode: 500, body: Data(), gate: held), for: url)

            let resend = Task { await ActivityTokenRegistration.flushPending(on: service) }
            try await waitUntil { SettingsAPIStub.requests(for: url).count == 1 }
            await service.unregister()
            held.open()
            await resend.value

            #expect(SettingsAPIStub.requests(for: url).count == 1)
        }
    }

    @Test("a sync-preferences PATCH that fails is sent again once a registration goes through")
    func failedSyncPreferencesPatchIsResentAfterRegistration() async throws {
        try await Self.withSyncPreferences {
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let service = Self.makeService(baseURL: baseURL)

            Defaults[.syncAssignments] = false
            await service.updateSyncPreferences()
            #expect(Defaults[.syncPreferencesPushPending])

            Self.expectAttempt(baseURL, registrations: 1)
            SettingsAPIStub.enqueue(
                .init(statusCode: 200, body: Self.preferencesBody(bulletinPushEnabled: true)),
                for: Self.preferencesURL(baseURL)
            )
            await service.update(deviceToken: Data([0xAB, 0xCD, 0xEF]))
            await service.awaitPendingRegistration()

            let patches = SettingsAPIStub.requests(for: Self.preferencesURL(baseURL))
            try #require(patches.count == 2)
            let body = try #require(SettingsAPIStub.bodyData(from: patches[1]))
            let resent = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(resent["sync_assignment_reminders"] as? Bool == false)
            #expect(!Defaults[.syncPreferencesPushPending])
        }
    }

    @Test(
        "without the class table the backend hears that everything is off, with assignments off that reminders are too, and the stored choices stay",
        arguments: [(false, true), (true, false), (true, true)]
    )
    func aSwitchTurnsOffWhatNeedsIt(courses: Bool, assignments: Bool) async throws {
        try await Self.withSyncPreferences {
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            Defaults[.syncCourses] = courses
            Defaults[.syncAssignments] = assignments

            await Self.makeService(baseURL: baseURL).updateSyncPreferences()

            let patch = try #require(SettingsAPIStub.requests(for: Self.preferencesURL(baseURL)).first)
            let body = try #require(SettingsAPIStub.bodyData(from: patch))
            let sent = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(sent["sync_courses"] as? Bool == courses)
            for key in ["sync_course_colors", "sync_course_names", "sync_live_activity"] {
                #expect(sent[key] as? Bool == courses, "\(key)")
            }
            #expect(sent["sync_assignments"] as? Bool == (courses && assignments))
            #expect(sent["sync_assignment_reminders"] as? Bool == (courses && assignments))
            #expect(Defaults[.syncAssignments] == assignments)
        }
    }

    @Test("a registration with no sync-preferences PATCH outstanding sends none")
    func registrationWithNothingPendingSendsNoSyncPreferences() async throws {
        try await Self.withSyncPreferences {
            Defaults[.syncPreferencesPushPending] = false
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let service = Self.makeService(baseURL: baseURL)
            Self.expectAttempt(baseURL, registrations: 1)

            await service.update(deviceToken: Data([0xAB, 0xCD, 0xEF]))
            await service.awaitPendingRegistration()

            let registrations = try Self.sentRegistrations(baseURL)
            #expect(registrations.count == 1)
            #expect(SettingsAPIStub.requests(for: Self.preferencesURL(baseURL)).isEmpty)
        }
    }

    @Test("with only the standard APNs token the device registers — it does not wait for a push-to-start token")
    func registersWithoutPushToStartToken() async throws {
        try await Self.withPinnedDeliveryPreferences {
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let debounces = OSAllocatedUnfairLock<[Duration]>(initialState: [])
            let service = Self.makeService(baseURL: baseURL, debounces: debounces)
            Self.expectAttempt(baseURL, registrations: 1)

            await service.update(deviceToken: Data([0xAB, 0xCD, 0xEF]))
            await service.awaitPendingRegistration()
            #expect(debounces.withLock { $0 } == [.milliseconds(250)])

            let sent = try Self.sentRegistrations(baseURL)
            try #require(sent.count == 1)
            let registration = sent[0]
            let token = try #require(registration["push_token"] as? [String: Any])
            #expect(token["token_kind"] as? String == "standard")
            #expect(token["token_value"] as? String == "abcdef")

            #expect(registration["client_device_id"] as? String == "test-device")
            #expect(registration["platform"] as? String == "ios")
            let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            #expect(appVersion != nil)
            #expect(registration["app_version"] as? String == appVersion)
            #expect(registration["locale"] as? String == PushRegistrationService.renderedLanguageTag)
            #expect(registration["cloud_sync_enabled"] as? Bool == Defaults[.cloudSyncEnabled])

            #expect(registration["bulletin_push_enabled"] as? Bool == false)
            #expect(registration["server_push_enabled"] as? Bool == false)

            #expect(await service.snapshot().lastRegisteredAt != nil)
        }
    }

    @Test("a push-to-start token that arrives later is attached by a second registration")
    func laterPushToStartTokenIsAttached() async throws {
        let baseURL = SettingsAPIStub.uniqueBaseURL()
        let debounces = OSAllocatedUnfairLock<[Duration]>(initialState: [])
        let service = Self.makeService(baseURL: baseURL, debounces: debounces)

        Self.expectAttempt(baseURL, registrations: 1)
        await service.update(deviceToken: Data([0x01, 0x02]))
        await service.awaitPendingRegistration()
        try #require(try Self.sentRegistrations(baseURL).map(Self.tokenKind) == ["standard"])

        Self.expectAttempt(baseURL, registrations: 2)
        await service.update(ptsTokenHex: "a1b2")
        await service.awaitPendingRegistration()
        #expect(debounces.withLock { $0 } == [.milliseconds(250), .milliseconds(250)])

        let secondAttempt = Array(try Self.sentRegistrations(baseURL).dropFirst())
        let pts = try #require(secondAttempt.first { Self.tokenKind($0) == "push_to_start" })
        let ptsToken = try #require(pts["push_token"] as? [String: Any])
        #expect(ptsToken["token_value"] as? String == "a1b2")
        #expect(ptsToken["scope_key"] as? String == "TigerDuckActivityAttributes")
        #expect(secondAttempt.contains { Self.tokenKind($0) == "standard" })
    }

    @Test("a registration that gave up goes again after a sign-in, and its error clears")
    func registrationThatGaveUpRegistersAgainAfterSignIn() async throws {
        try await Self.withSyncPreferences {
            Defaults[.syncPreferencesPushPending] = false
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let retries = OSAllocatedUnfairLock<[Duration]>(initialState: [])
            let service = Self.makeService(baseURL: baseURL, retries: retries)
            try await Self.registerUntilGivenUp(service, baseURL: baseURL, retries: retries)

            Self.expectAttempt(baseURL, registrations: 1)
            await service.registerAgain()
            await service.awaitPendingRegistration()

            let registrations = try Self.sentRegistrations(baseURL)
            #expect(registrations.count == 5)
            let snapshot = await service.snapshot()
            #expect(snapshot.lastError == nil)
            #expect(snapshot.lastRegisteredAt != nil)
        }
    }

    @Test("turning TigerSync on after a registration gave up registers the device again")
    func turningSyncOnRegistersAgainAfterAFailedRegistration() async throws {
        try await Self.withSyncPreferences {
            Defaults[.syncPreferencesPushPending] = false
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let retries = OSAllocatedUnfairLock<[Duration]>(initialState: [])
            let service = Self.makeService(baseURL: baseURL, retries: retries)
            try await Self.registerUntilGivenUp(service, baseURL: baseURL, retries: retries)

            SettingsAPIStub.enqueue(
                .init(statusCode: 200, body: Self.preferencesBody(bulletinPushEnabled: true)),
                for: Self.preferencesURL(baseURL)
            )
            Self.expectAttempt(baseURL, registrations: 1)
            await service.updateCloudSyncEnabled(true)
            await service.awaitPendingRegistration()

            let registrations = try Self.sentRegistrations(baseURL)
            #expect(registrations.count == 5)
            let snapshot = await service.snapshot()
            #expect(snapshot.lastError == nil)
            #expect(snapshot.lastRegisteredAt != nil)
        }
    }

    @Test("a return to the app after a registration gave up registers the device again")
    func returnToAppRegistersAgainAfterARegistrationGaveUp() async throws {
        try await Self.withSyncPreferences {
            Defaults[.syncPreferencesPushPending] = false
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let retries = OSAllocatedUnfairLock<[Duration]>(initialState: [])
            let service = Self.makeService(baseURL: baseURL, retries: retries)
            try await Self.registerUntilGivenUp(service, baseURL: baseURL, retries: retries)

            Self.expectAttempt(baseURL, registrations: 1)
            await service.registerAgainIfGaveUp()
            await service.awaitPendingRegistration()

            let registrations = try Self.sentRegistrations(baseURL)
            #expect(registrations.count == 5)
            let snapshot = await service.snapshot()
            #expect(snapshot.lastError == nil)
            #expect(snapshot.lastRegisteredAt != nil)
        }
    }

    @Test("a return to the app after a registration went through sends no second one")
    func returnToAppAfterARegistrationSendsNoSecond() async throws {
        try await Self.withSyncPreferences {
            Defaults[.syncPreferencesPushPending] = false
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let service = Self.makeService(baseURL: baseURL)
            Self.expectAttempt(baseURL, registrations: 1)
            await service.update(deviceToken: Data([0xAB, 0xCD, 0xEF]))
            await service.awaitPendingRegistration()

            await service.registerAgainIfGaveUp()
            await service.awaitPendingRegistration()

            let registrations = try Self.sentRegistrations(baseURL)
            #expect(registrations.count == 1)
        }
    }

    @Test("turning TigerSync on after a registration went through sends no second one")
    func turningSyncOnAfterARegistrationSendsNoSecond() async throws {
        try await Self.withSyncPreferences {
            Defaults[.syncPreferencesPushPending] = false
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let service = Self.makeService(baseURL: baseURL)
            Self.expectAttempt(baseURL, registrations: 1)
            await service.update(deviceToken: Data([0xAB, 0xCD, 0xEF]))
            await service.awaitPendingRegistration()

            SettingsAPIStub.enqueue(
                .init(statusCode: 200, body: Self.preferencesBody(bulletinPushEnabled: true)),
                for: Self.preferencesURL(baseURL)
            )
            await service.updateCloudSyncEnabled(true)
            await service.awaitPendingRegistration()

            let registrations = try Self.sentRegistrations(baseURL)
            #expect(registrations.count == 1)
        }
    }

    private static func serverCloudSyncEnabled(_ baseURL: URL) throws -> Bool? {
        try SettingsAPIStub.requests(under: baseURL).compactMap { request -> Bool? in
            guard let body = SettingsAPIStub.bodyData(from: request) else { return nil }
            let json = try JSONSerialization.jsonObject(with: body) as? [String: Any]
            return json?["cloud_sync_enabled"] as? Bool
        }.last
    }

    @Test("a confirmed turn-off throws and leaves the device's switch on when the backend fails or still says on, and turns it off once the backend says off", arguments: [PenPalPausingSwitch.tigerSync, .courses])
    func confirmedTurnOff(which: PenPalPausingSwitch) async throws {
        try await Self.withSyncPreferences {
            let field = which == .tigerSync ? "cloud_sync_enabled" : "sync_courses"
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let service = Self.makeService(baseURL: baseURL)
            let stillOn = Self.preferencesBody(bulletinPushEnabled: true)
            let off = Data(String(decoding: stillOn, as: UTF8.self).replacingOccurrences(of: "\"\(field)\": true", with: "\"\(field)\": false").utf8)
            #expect(off != stillOn)
            let failed = Data(#"{"error":"internal_error","message":"internal_error"}"#.utf8)
            Defaults[.syncCourses] = true
            Defaults[.cloudSyncEnabled, for: testSignIn] = true
            func isOn() -> Bool { which == .tigerSync ? Defaults[.cloudSyncEnabled] : Defaults[.syncCourses] }

            for (status, body) in [(500, failed), (200, stillOn)] {
                SettingsAPIStub.enqueue(.init(statusCode: status, body: body), for: Self.preferencesURL(baseURL))
                await #expect(throws: (any Error).self) { try await service.confirmOff(which, for: testSignIn) }
                #expect(isOn())
            }
            SettingsAPIStub.enqueue(.init(statusCode: 200, body: off), for: Self.preferencesURL(baseURL))
            try await service.confirmOff(which, for: testSignIn)
            #expect(!isOn())

            let sent = try SettingsAPIStub.requests(for: Self.preferencesURL(baseURL)).compactMap { request in
                try JSONSerialization.jsonObject(with: try #require(SettingsAPIStub.bodyData(from: request))) as? [String: Bool]
            }
            #expect(sent == Array(repeating: [field: false], count: 3))
    
        }
    }

    @Test("a write of the switches queued behind a confirmed course turn-off sends the course switch as off")
    func aQueuedWriteFollowsTheTurnOff() async throws {
        try await Self.withSyncPreferences {
            Defaults[.syncCourses] = true
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let service = Self.makeService(baseURL: baseURL)
            let gate = SettingsAPIStub.ReplyGate()
            defer { gate.open() }
            let stillOn = String(decoding: Self.preferencesBody(bulletinPushEnabled: true), as: UTF8.self)
            let off = Data(stillOn.replacingOccurrences(of: "\"sync_courses\": true", with: "\"sync_courses\": false").utf8)
            SettingsAPIStub.enqueue(.init(statusCode: 200, body: off, gate: gate), for: Self.preferencesURL(baseURL))
            SettingsAPIStub.enqueue(.init(statusCode: 200, body: off), for: Self.preferencesURL(baseURL))

            let turnOff = Task { try await service.confirmOff(.courses, for: testSignIn) }
            try await waitUntil { SettingsAPIStub.requests(for: Self.preferencesURL(baseURL)).count == 1 }
            let queued = Task { await service.updateSyncPreferences() }
            gate.open()
            try await turnOff.value
            await queued.value

            let last = try #require(SettingsAPIStub.requests(for: Self.preferencesURL(baseURL)).last)
            let body = try #require(SettingsAPIStub.bodyData(from: last))
            let sent = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(sent["sync_courses"] as? Bool == false)
        }
    }

    @Test("a confirmed course turn-off whose answer never came leaves the device's switches to be sent again, as still on")
    func lostCourseTurnOffIsResent() async throws {
        try await Self.withSyncPreferences {
            Defaults[.syncPreferencesPushPending] = false
            Defaults[.syncCourses] = true
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let service = Self.makeService(baseURL: baseURL)

            await #expect(throws: (any Error).self) { try await service.confirmOff(.courses, for: testSignIn) }
            #expect(Defaults[.syncPreferencesPushPending])

            SettingsAPIStub.enqueue(
                .init(statusCode: 200, body: Self.preferencesBody(bulletinPushEnabled: true)), for: Self.preferencesURL(baseURL)
            )
            await service.resendSyncPreferencesIfPending()

            let patches = SettingsAPIStub.requests(for: Self.preferencesURL(baseURL))
            let last = try #require(patches.last)
            let body = try #require(SettingsAPIStub.bodyData(from: last))
            let resent = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(resent["sync_courses"] as? Bool == true)
            #expect(!Defaults[.syncPreferencesPushPending])
        }
    }

    @Test("a TigerSync switch PATCH waits for the one before it, so turning it off and on at once leaves the server on")
    func quickOffThenOnLeavesTheServerOn() async throws {
        let baseURL = SettingsAPIStub.uniqueBaseURL()
        let service = Self.makeService(baseURL: baseURL)
        let gate = SettingsAPIStub.ReplyGate()
        defer { gate.open() }
        let reply = Self.preferencesBody(bulletinPushEnabled: true)
        SettingsAPIStub.enqueue(.init(statusCode: 200, body: reply, gate: gate), for: Self.preferencesURL(baseURL))
        SettingsAPIStub.enqueue(.init(statusCode: 200, body: reply), for: Self.preferencesURL(baseURL))

        let off = Task { await service.updateCloudSyncEnabled(false) }
        try await waitUntil { SettingsAPIStub.requests(for: Self.preferencesURL(baseURL)).count == 1 }
        let on = Task { await service.updateCloudSyncEnabled(true) }
        while await service.cloudSyncPatchesInLine < 2,
              SettingsAPIStub.requests(for: Self.preferencesURL(baseURL)).count < 2 {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(SettingsAPIStub.requests(for: Self.preferencesURL(baseURL)).count == 1)
        gate.open()
        await off.value
        await on.value

        #expect(try Self.serverCloudSyncEnabled(baseURL) == true)
        #expect(SettingsAPIStub.requests(for: Self.preferencesURL(baseURL)).count == 2)
    }

    @Test("a switch is under way until the backend has answered it", arguments: [PenPalPausingSwitch.tigerSync, .courses])
    func switchUnderWay(which: PenPalPausingSwitch) async throws {
        try await Self.withSyncPreferences {
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let service = Self.makeService(baseURL: baseURL)
            let gate = SettingsAPIStub.ReplyGate()
            defer { gate.open() }
            SettingsAPIStub.enqueue(
                .init(statusCode: 200, body: Self.preferencesBody(bulletinPushEnabled: true), gate: gate), for: Self.preferencesURL(baseURL)
            )
            let switched = Task {
                if which == .tigerSync { await service.updateCloudSyncEnabled(false) } else { await service.updateSyncPreferences() }
            }
            try await waitUntil { SettingsAPIStub.requests(for: Self.preferencesURL(baseURL)).count == 1 }
            #expect(await service.switchesUnderWay.count == 1)
            gate.open()
            await switched.value
            #expect(await service.switchesUnderWay.isEmpty)
        }
    }

    @Test("turning TigerSync off while a registration is out leaves the server off")
    func switchTurnedOffDuringARegistrationEndsOff() async throws {
        try await Self.withSyncPreferences {
            let savedSync = Defaults[.cloudSyncEnabled]
            defer { Defaults[.cloudSyncEnabled, for: testSignIn] = savedSync }
            Defaults[.syncPreferencesPushPending] = false
            Defaults[.cloudSyncEnabled, for: testSignIn] = true
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let service = Self.makeService(baseURL: baseURL)
            Self.expectAttempt(baseURL, registrations: 1)
            await service.update(deviceToken: Data([0xAB, 0xCD, 0xEF]))
            await service.awaitPendingRegistration()

            let gate = SettingsAPIStub.ReplyGate()
            defer { gate.open() }
            let registered = Data(#"{"device_id":"server-device","push_token_id":1}"#.utf8)
            SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data("{}".utf8)), for: Self.announceURL(baseURL))
            SettingsAPIStub.enqueue(.init(statusCode: 200, body: registered, gate: gate), for: Self.registerURL(baseURL))
            SettingsAPIStub.enqueue(.init(statusCode: 200, body: registered), for: Self.registerURL(baseURL))
            SettingsAPIStub.enqueue(
                .init(statusCode: 200, body: Self.preferencesBody(bulletinPushEnabled: true)),
                for: Self.preferencesURL(baseURL)
            )
            await service.update(ptsTokenHex: "a1b2")
            try await waitUntil { SettingsAPIStub.requests(for: Self.registerURL(baseURL)).count == 2 }

            Defaults[.cloudSyncEnabled, for: testSignIn] = false
            let patch = Task { await service.updateCloudSyncEnabled(false) }
            for _ in 0..<60 where SettingsAPIStub.requests(for: Self.preferencesURL(baseURL)).isEmpty {
                try await Task.sleep(for: .milliseconds(5))
            }
            gate.open()
            await patch.value
            await service.awaitPendingRegistration()

            #expect(try Self.serverCloudSyncEnabled(baseURL) == false)
            #expect(SettingsAPIStub.requests(for: Self.preferencesURL(baseURL)).count == 1)
        }
    }

    @Test("a registration already running when the session comes back is not started a second time")
    func runningRegistrationIsNotStartedAgain() async throws {
        try await Self.withSyncPreferences {
            Defaults[.syncPreferencesPushPending] = false
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let session = HeldRegistrationSession(signedIn: true)
            let service = Self.makeService(baseURL: baseURL, authHeader: { await session.header() })
            Self.expectAttempt(baseURL, registrations: 1)

            await service.update(deviceToken: Data([0xAB, 0xCD, 0xEF]))
            await session.waitUntilHeld()
            await service.registerAgain()
            session.release()
            await service.awaitPendingRegistration()

            #expect(SettingsAPIStub.requests(for: Self.announceURL(baseURL)).count == 1)
            let registrations = try Self.sentRegistrations(baseURL)
            #expect(registrations.count == 1)
            #expect(await service.snapshot().lastError == nil)
        }
    }

    @Test("a registration that finds no session is followed at once by one with the session restored meanwhile")
    func registrationWithoutSessionIsFollowedAtOnce() async throws {
        try await Self.withSyncPreferences {
            Defaults[.syncPreferencesPushPending] = false
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let session = HeldRegistrationSession(signedIn: false)
            let debounces = OSAllocatedUnfairLock<[Duration]>(initialState: [])
            let retries = OSAllocatedUnfairLock<[Duration]>(initialState: [])
            let service = Self.makeService(
                baseURL: baseURL, debounces: debounces, retries: retries,
                authHeader: { await session.header() }
            )
            SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data("{}".utf8)), for: Self.announceURL(baseURL))
            Self.expectAttempt(baseURL, registrations: 1)

            await service.update(deviceToken: Data([0xAB, 0xCD, 0xEF]))
            await session.waitUntilHeld()
            session.signIn()
            await service.registerAgain()
            session.release()
            await service.awaitPendingRegistration()

            #expect(retries.withLock { $0 }.isEmpty)
            #expect(debounces.withLock { $0 } == [.milliseconds(250), .milliseconds(250)])
            #expect(SettingsAPIStub.requests(for: Self.announceURL(baseURL)).count == 2)
            let registrations = SettingsAPIStub.requests(for: Self.registerURL(baseURL))
            try #require(registrations.count == 1)
            #expect(registrations[0].value(forHTTPHeaderField: "Authorization") == HeldRegistrationSession.bearer)
            let snapshot = await service.snapshot()
            #expect(snapshot.lastError == nil)
            #expect(snapshot.lastRegisteredAt != nil)
        }
    }

    @Test("a registration that finds no session says so, until one goes out and the backend refuses it")
    func registrationRecordsWhetherItFoundNoSession() async throws {
        let baseURL = SettingsAPIStub.uniqueBaseURL()
        let header = OSAllocatedUnfairLock<String?>(initialState: nil)
        let service = Self.makeService(baseURL: baseURL, authHeader: { header.withLock { $0 } })
        for _ in 0..<4 {
            SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data("{}".utf8)), for: Self.announceURL(baseURL))
        }

        await service.update(deviceToken: Data([0xAB, 0xCD, 0xEF]))
        await service.awaitPendingRegistration()
        #expect(await service.snapshot().lastAttemptFoundNoSession)

        header.withLock { $0 = "Bearer test" }
        for _ in 0..<4 { Self.expectRefusedAttempt(baseURL) }
        await service.registerAgain()
        await service.awaitPendingRegistration()

        try #require(SettingsAPIStub.requests(for: Self.registerURL(baseURL)).count == 4)
        #expect(await !service.snapshot().lastAttemptFoundNoSession)
    }

    @Test("a bulletin opt-out the server rejects leaves the local preference alone")
    func rejectedBulletinPatchDoesNotPersist() async throws {
        await Self.withBulletinPreference(startingAt: true) {
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let service = Self.makeService(baseURL: baseURL)
            SettingsAPIStub.enqueue(
                .init(statusCode: 500, body: Data(#"{"error":"internal_error","message":"internal_error"}"#.utf8)),
                for: Self.preferencesURL(baseURL)
            )

            await #expect(throws: (any Error).self) {
                try await service.update(.bulletin, false)
            }

            #expect(Defaults[.bulletinPushEnabled] == true)
        }
    }

    @Test("a bulletin opt-out the server accepts is persisted locally")
    func acceptedBulletinPatchPersists() async throws {
        try await Self.withBulletinPreference(startingAt: true) {
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let service = Self.makeService(baseURL: baseURL)
            SettingsAPIStub.enqueue(
                .init(statusCode: 200, body: Self.preferencesBody(bulletinPushEnabled: false)),
                for: Self.preferencesURL(baseURL)
            )

            try await service.update(.bulletin, false)

            #expect(Defaults[.bulletinPushEnabled] == false)
        }
    }

    @Test("the pen pal switch is kept once the server confirms it, and by itself", arguments: [false, nil])
    func penPalPatch(answered: Bool?) async throws {
        try await Self.withBulletinPreference(startingAt: true) {
            let saved = Defaults[.penPalPushEnabled]
            defer { Defaults[.penPalPushEnabled] = saved }
            Defaults[.penPalPushEnabled] = true
            let baseURL = SettingsAPIStub.uniqueBaseURL(), url = Self.preferencesURL(baseURL)
            SettingsAPIStub.enqueue(
                .init(statusCode: 200, body: Self.preferencesBody(bulletinPushEnabled: true, penPalPushEnabled: answered)), for: url
            )

            let service = Self.makeService(baseURL: baseURL)
            if answered == nil {
                await #expect(throws: (any Error).self) { try await service.update(.penPal, false) }
            } else {
                try await service.update(.penPal, false)
            }

            #expect(Defaults[.penPalPushEnabled] == (answered ?? true))
            #expect(Defaults[.bulletinPushEnabled])
            let body = try #require(SettingsAPIStub.requests(for: url).first.flatMap(SettingsAPIStub.bodyData))
            #expect(try JSONSerialization.jsonObject(with: body) as? [String: Bool] == ["pen_pal_push_enabled": false])
        }
    }

    @Test("a 200 without the bulletin switch is not treated as success")
    func unconfirmedBulletinPatchDoesNotPersist() async throws {
        await Self.withBulletinPreference(startingAt: true) {
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let service = Self.makeService(baseURL: baseURL)
            SettingsAPIStub.enqueue(
                .init(statusCode: 200, body: Self.preferencesBody(bulletinPushEnabled: nil)),
                for: Self.preferencesURL(baseURL)
            )

            await #expect(throws: (any Error).self) {
                try await service.update(.bulletin, false)
            }

            #expect(Defaults[.bulletinPushEnabled] == true)
        }
    }

    @Test("a 200 echoing the opposite value is not treated as success either")
    func contradictedBulletinPatchDoesNotPersist() async throws {
        await Self.withBulletinPreference(startingAt: true) {
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let service = Self.makeService(baseURL: baseURL)
            SettingsAPIStub.enqueue(
                .init(statusCode: 200, body: Self.preferencesBody(bulletinPushEnabled: true)),
                for: Self.preferencesURL(baseURL)
            )

            await #expect(throws: (any Error).self) {
                try await service.update(.bulletin, false)
            }

            #expect(Defaults[.bulletinPushEnabled] == true)
        }
    }
}

private final class HeldRegistrationSession: Sendable {
    static let bearer = "Bearer restored"

    private let held: AsyncStream<Void>
    private let heldContinuation: AsyncStream<Void>.Continuation
    private let released: AsyncStream<Void>
    private let releasedContinuation: AsyncStream<Void>.Continuation
    private let calls = OSAllocatedUnfairLock(initialState: 0)
    private let isSignedIn: OSAllocatedUnfairLock<Bool>

    init(signedIn: Bool) {
        (held, heldContinuation) = AsyncStream.makeStream()
        (released, releasedContinuation) = AsyncStream.makeStream()
        isSignedIn = OSAllocatedUnfairLock(initialState: signedIn)
    }

    func header() async -> String? {
        let header = isSignedIn.withLock { $0 } ? Self.bearer : nil
        if calls.withLock({ count in count += 1; return count }) == 1 {
            heldContinuation.yield()
            for await _ in released {}
        }
        return header
    }

    func signIn() {
        isSignedIn.withLock { $0 = true }
    }

    func waitUntilHeld() async {
        for await _ in held { return }
    }

    func release() {
        releasedContinuation.finish()
    }
}
