import Defaults
import Foundation
import StoreKit

/// No StoreKit API tells an app the newest build in TestFlight.
nonisolated struct TestFlightBuilds: Decodable, Equatable, Sendable {
    struct Build: Decodable, Equatable, Sendable {
        let version: String
        let build: String

        var number: Int { Int(build) ?? 0 }
    }

    let `internal`: Build?
    let external: Build?
}

@MainActor
struct TestFlightLookup {
    /// TestFlight opens the app's page for this link, which Apple does not document.
    nonisolated static let appPage = URL.knownGood("itms-beta://beta.itunes.apple.com/v1/app")
        .appending(path: "\(AppStoreLookup.appID)")

    var installedBuild = AppVersion.bundleBuild.flatMap(Int.init) ?? 0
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
        if installedBuild > builds.external?.number ?? 0 { Defaults[.internalTestFlightBuild] = installedBuild }
        let isInternalTester = Defaults[.internalTestFlightBuild] == installedBuild
        let newest = isInternalTester ? builds.internal ?? builds.external : builds.external
        return newest.flatMap { $0.number > installedBuild ? $0 : nil }
    }

    private static func runsInSandbox() async -> Bool {
        #if DEBUG
        false
        #else
        (try? await AppTransaction.shared)?.unsafePayloadValue.environment == .sandbox
        #endif
    }
}
