import Defaults
import Foundation
import StoreKit

/// No StoreKit API tells an app the newest build in TestFlight.
nonisolated struct TestFlightBuilds: Decodable, Equatable, Sendable {
    struct Build: Decodable, Equatable, Sendable {
        let version: String
        let build: String

        var label: String { "\(version) (\(build))" }
    }

    let `internal`: Build?
    let external: Build?
}

@MainActor
struct TestFlightLookup {
    /// TestFlight opens the app's page for this link, which Apple does not document.
    nonisolated static let appPage = URL.knownGood("itms-beta://beta.itunes.apple.com/v1/app")
        .appending(path: "\(AppStoreLookup.appID)")

    var installed = TestFlightBuilds.Build(version: AppVersion.bundleShortVersion ?? "", build: AppVersion.bundleBuild ?? "")
    var client = BackendClient()
    var isInstalledFromTestFlight: () async -> Bool = Self.runsInSandbox

    nonisolated init() {}

    func newerBuild() async throws -> TestFlightBuilds.Build? {
        var request = BackendRequest("GET", "app-builds/testflight")
        request.authenticated = false
        request.query = [
            URLQueryItem(name: "platform", value: PushDeviceClass.platform(for: PushDeviceClass.resolvedForBuild)),
        ]
        let builds = try await client.send(request, as: TestFlightBuilds.self)
        if builds.external.map({ Self.isNewer(installed, than: $0) }) ?? true { Defaults[.internalTestFlightBuild] = installed.label }
        let isInternalTester = Defaults[.internalTestFlightBuild] == installed.label
        let newest = isInternalTester ? builds.internal ?? builds.external : builds.external
        return newest.flatMap { Self.isNewer($0, than: installed) ? $0 : nil }
    }

    /// App Store Connect lets a new version start its build numbers over.
    private static func isNewer(_ build: TestFlightBuilds.Build, than other: TestFlightBuilds.Build) -> Bool {
        if let version = AppVersion(build.version), let otherVersion = AppVersion(other.version), version != otherVersion {
            return version > otherVersion
        }
        return Int(build.build) ?? 0 > Int(other.build) ?? 0
    }

    private static func runsInSandbox() async -> Bool {
        #if DEBUG
        false
        #else
        (try? await AppTransaction.shared)?.unsafePayloadValue.environment == .sandbox
        #endif
    }
}
