import Defaults
import Foundation
import Testing
@testable import TigerDuck

@Suite("Update check")
@MainActor
struct UpdateCheckTests {

    private final class ReportRecorder: @unchecked Sendable {
        private let lock = NSLock()
        private var _errors: [any Error] = []

        var errors: [any Error] { lock.withLock { _errors } }

        func record(_ error: any Error, _ context: [String: String]) {
            lock.withLock { _errors.append(error) }
        }
    }

    private static func lookupURL(bundleId: String) throws -> URL {
        try #require(URL(
            string: "https://itunes.apple.com/lookup?bundleId=\(bundleId)&country=\(AppConstants.appStoreLookupStorefront)"
        ))
    }

    private static func makeCoordinator(
        storeVersion: String,
        replies: Int = 1,
        bundleId: String = "test.\(UUID().uuidString)",
        reports: ReportRecorder = ReportRecorder()
    ) throws -> UpdateNotifyCoordinator {
        let url = try lookupURL(bundleId: bundleId)
        let body = try JSONSerialization.data(withJSONObject: [
            "resultCount": 1,
            "results": [["version": storeVersion, "trackId": 6761084888]],
        ])
        for _ in 0..<replies {
            SettingsAPIStub.enqueue(.init(statusCode: 200, body: body), for: url)
        }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        return UpdateNotifyCoordinator(
            bundleId: bundleId,
            session: URLSession(configuration: config),
            reportError: reports.record
        )
    }

    private static func checkManually(_ coordinator: UpdateNotifyCoordinator, times: Int = 1) async {
        await withExclusiveRealDefaults {
            let savedCheckAt = Defaults[.lastUpdateCheckAt]
            let savedReported = Defaults[.lastReportedUnparseableStoreVersion]
            defer {
                Defaults[.lastUpdateCheckAt] = savedCheckAt
                Defaults[.lastReportedUnparseableStoreVersion] = savedReported
            }
            Defaults[.lastReportedUnparseableStoreVersion] = nil
            for _ in 0..<times {
                await coordinator.checkManually()
            }
        }
    }

    /// App Store Connect takes the version as free text, and 2.2.0 went out
    /// as "v2.2.0". The prefix made the store version unparseable, which
    /// read as "not newer": no build was ever offered an update.
    @Test("a newer store version is offered, with or without a leading v",
          arguments: ["v99.0.0", "V99.0.0", "99.0.0"])
    func offersNewerStoreVersion(storeVersion: String) async throws {
        let coordinator = try Self.makeCoordinator(storeVersion: storeVersion)

        await Self.checkManually(coordinator)

        #expect(coordinator.pendingUpdate?.latestVersion == "99.0.0")
    }

    @Test("each check asks a URL of its own, since Apple's CDN repeats a URL's answer for a day")
    func everyCheckAsksItsOwnURL() async throws {
        let bundleId = "test.\(UUID().uuidString)"
        let coordinator = try Self.makeCoordinator(storeVersion: "0.0.1", replies: 2, bundleId: bundleId)

        await Self.checkManually(coordinator, times: 2)

        let asked = try SettingsAPIStub.requests(for: Self.lookupURL(bundleId: bundleId)).compactMap(\.url)
        #expect(asked.count == 2 && Set(asked).count == 2)
    }

    @Test("a v-prefixed store version that is not newer is up to date")
    func olderPrefixedStoreVersionIsUpToDate() async throws {
        let coordinator = try Self.makeCoordinator(storeVersion: "v0.0.1")

        await Self.checkManually(coordinator)

        #expect(coordinator.lastManualCheckResult == .upToDate)
        #expect(coordinator.pendingUpdate == nil)
    }

    @Test("an unreadable store version is a failed check, not up to date")
    func unreadableStoreVersionFailsTheCheck() async throws {
        let reports = ReportRecorder()
        let coordinator = try Self.makeCoordinator(storeVersion: "2.3.0-beta", reports: reports)

        await Self.checkManually(coordinator)

        #expect(coordinator.lastManualCheckResult == .failed(.appStore))
        #expect(coordinator.pendingUpdate == nil)
        #expect(reports.errors.count == 1)
    }

    @Test("repeated manual checks report an unreadable store version once")
    func unreadableStoreVersionIsReportedOnce() async throws {
        let reports = ReportRecorder()
        let coordinator = try Self.makeCoordinator(storeVersion: "2.3.0-beta", replies: 3, reports: reports)

        await Self.checkManually(coordinator, times: 3)

        #expect(coordinator.lastManualCheckResult == .failed(.appStore))
        #expect(reports.errors.count == 1)
    }

    private static let backend = URL.knownGood("https://builds.test/v4")

    private static func testFlightCoordinator(
        installed: Int, version: String = "4.3.0", answer: String, status: Int = 200
    ) -> UpdateNotifyCoordinator {
        let base = backend.appending(path: UUID().uuidString)
        let platform = PushDeviceClass.platform(for: PushDeviceClass.resolvedForBuild)
        SettingsAPIStub.enqueue(
            .init(statusCode: status, body: Data(answer.utf8)),
            for: base.appending(path: "app-builds/testflight").appending(queryItems: [URLQueryItem(name: "platform", value: platform)])
        )
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        let session = URLSession(configuration: config)
        var lookup = TestFlightLookup()
        lookup.installed = .init(version: version, build: "\(installed)")
        lookup.client = BackendClient(baseURL: { base }, session: session)
        lookup.isInstalledFromTestFlight = { true }
        return UpdateNotifyCoordinator(bundleId: "test.testflight", session: session, testFlight: lookup)
    }

    private static func withTestFlightDefaults(_ body: () async throws -> Void) async rethrows {
        try await withExclusiveRealDefaults {
            let saved = (Defaults[.lastUpdateCheckAt], Defaults[.internalTestFlightBuild])
            defer { (Defaults[.lastUpdateCheckAt], Defaults[.internalTestFlightBuild]) = saved }
            Defaults[.internalTestFlightBuild] = nil
            try await body()
        }
    }

    private static func builds(internal: Int, external: Int?) -> String {
        let external = external.map { build in "{\"version\": \"4.3.0\", \"build\": \"\(build)\"}" } ?? "null"
        return "{\"internal\": {\"version\": \"4.3.1\", \"build\": \"\(`internal`)\"}, \"external\": \(external)}"
    }

    @Test("a TestFlight install is offered its audience's newest build, in TestFlight", arguments: [
        (155, 158, 156, "4.3.0 (156)"), (156, 158, 156, nil), (157, 158, 156, "4.3.1 (158)"), (158, 158, 156, nil),
        (99, 100, nil, "4.3.1 (100)"),
    ] as [(Int, Int, Int?, String?)])
    func testFlightOffer(installed: Int, internalBuild: Int, externalBuild: Int?, offered: String?) async throws {
        try await Self.withTestFlightDefaults {
            let coordinator = Self.testFlightCoordinator(
                installed: installed, version: installed == internalBuild ? "4.3.1" : "4.3.0",
                answer: Self.builds(internal: internalBuild, external: externalBuild)
            )
            await coordinator.checkManually()

            #expect(coordinator.pendingUpdate?.latestVersion == offered)
            if let pending = coordinator.pendingUpdate {
                #expect(pending.url.scheme == "itms-beta" && pending.url.lastPathComponent == "\(AppStoreLookup.appID)")
                #expect(pending.message == offered)
            }
            if offered == nil { #expect(coordinator.lastManualCheckResult == .upToDate) }
        }
    }

    @Test("a newer version is offered though its build numbers started over, and makes no internal tester of who waits for it")
    func buildNumbersThatStartOver() async throws {
        try await Self.withTestFlightDefaults {
            let coordinator = Self.testFlightCoordinator(
                installed: 158,
                answer: #"{"internal": {"version": "4.4.0", "build": "2"}, "external": {"version": "4.3.1", "build": "1"}}"#
            )
            await coordinator.checkManually()

            #expect(coordinator.pendingUpdate?.latestVersion == "4.3.1 (1)")
            #expect(Defaults[.internalTestFlightBuild] == nil)
        }
    }

    @Test("an internal tester stays one after the build they run is also released to external testers")
    func internalTesterIsRemembered() async throws {
        try await Self.withTestFlightDefaults {
            await Self.testFlightCoordinator(installed: 157, answer: Self.builds(internal: 157, external: 156)).checkManually()
            let later = Self.testFlightCoordinator(installed: 157, answer: Self.builds(internal: 158, external: 157))
            await later.checkManually()

            #expect(later.pendingUpdate?.latestVersion == "4.3.1 (158)")
        }
    }

    @Test("a build once newer than the external one makes no internal tester of who runs a later external build")
    func internalTesterIsForgotten() async throws {
        try await Self.withTestFlightDefaults {
            await Self.testFlightCoordinator(installed: 157, answer: Self.builds(internal: 157, external: 156)).checkManually()
            let later = Self.testFlightCoordinator(installed: 160, answer: Self.builds(internal: 161, external: 160))
            await later.checkManually()

            #expect(later.lastManualCheckResult == .upToDate)
        }
    }

    @Test("the first background check of a new install, as App Review makes, offers nothing from TestFlight")
    func firstBackgroundCheckOnlyStartsTheClock() async throws {
        try await Self.withTestFlightDefaults {
            let coordinator = Self.testFlightCoordinator(installed: 157, answer: Self.builds(internal: 158, external: 156))
            Defaults[.lastUpdateCheckAt] = nil
            let wasOnboarded = Defaults[.hasCompletedOnboarding]
            defer { Defaults[.hasCompletedOnboarding] = wasOnboarded }
            Defaults[.hasCompletedOnboarding] = true
            for _ in 0..<2 { coordinator.checkInBackground() }
            try await waitUntil { Defaults[.lastUpdateCheckAt] != nil }
            try await Task.sleep(for: .milliseconds(300))
            #expect(coordinator.pendingUpdate == nil)

            Defaults[.lastUpdateCheckAt] = .distantPast
            coordinator.checkInBackground()
            try await waitUntil { coordinator.pendingUpdate != nil }
            #expect(coordinator.pendingUpdate?.latestVersion == "4.3.1 (158)")
        }
    }

    @Test("a backend that knows no builds is a failed check that does not name the App Store")
    func testFlightFailure() async throws {
        try await Self.withTestFlightDefaults {
            let coordinator = Self.testFlightCoordinator(installed: 1, answer: #"{"error": "testflight_builds_not_found"}"#, status: 404)
            await coordinator.checkManually()

            #expect(coordinator.lastManualCheckResult == .failed(.testFlight))
            #expect(coordinator.lastManualCheckResult?.message.isEmpty == true)
        }
    }
}
