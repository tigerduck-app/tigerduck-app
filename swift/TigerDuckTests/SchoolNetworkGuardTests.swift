import Foundation
import Testing
@testable import TigerDuck

/// Each school seam left at its default stops at `SchoolNetworkGuard`, which names it and sends
/// nothing. Serialized: `capturing` takes what the guard stops from every test running meanwhile.
/// The Moodle and SSO tests hold the real-defaults gate, as the tests that sign the shared token
/// service out or queue on the stored-password posts do.
@Suite("School network guard", .serialized)
@MainActor
struct SchoolNetworkGuardTests {
    private static func firstAskedToLoad(_ configuration: URLSessionConfiguration) -> AnyClass? {
        let refusals = [ObjectIdentifier(DemoRequestRefusal.self), ObjectIdentifier(PausedHostAnswer.self)]
        return configuration.protocolClasses?.first { !refusals.contains(ObjectIdentifier($0)) }
    }

    @Test("every configuration the app builds its sessions from starts with the guard, after the app's own refusals")
    func sessionsStartWithTheGuard() {
        let configurations = [
            URLSessionConfiguration.default,
            URLSessionConfiguration.ephemeral,
            MoodleTokenHarvest.harvestConfiguration(),
            NTUSTSessionManager.shared.session.configuration,
            MoodleWebserviceClient.session.configuration,
            SemesterCatalog.session.configuration,
        ]

        for configuration in configurations {
            #expect(Self.firstAskedToLoad(configuration) == SchoolNetworkGuard.self)
        }
    }

    @Test("the guard takes every NTUST host by name, whatever its TLS pins, and no other host")
    func schoolHostsByName() {
        func seam(_ host: String) -> String? {
            SchoolNetworkGuard.seam(of: URLRequest(url: URL(string: "https://\(host)/")!))
        }

        for host in ["www.ntust.edu.tw", "NTUST.EDU.TW.", "api.lib.ntust.edu.tw", "mail.ntust.edu.tw"] {
            #expect(seam(host) != nil, "\(host)")
        }
        for host in ["settings-stub.invalid", "ntust.edu.tw.example.com", "notntust.edu.tw"] {
            #expect(seam(host) == nil, "\(host)")
        }
    }

    @Test("the Moodle token harvest stops at the guard")
    func moodleTokenHarvest() async {
        await withExclusiveRealDefaults { () async -> Void in
            let blocked = await SchoolNetworkGuard.capturing {
                _ = await #expect(throws: (any Error).self) {
                    try await MoodleTokenService.shared.obtainToken(studentId: "B11000000", password: "password", for: testSignIn)
                }
            }

            #expect(blocked.map(\.seam) == ["Moodle token harvest"])
        }
    }

    @Test("a Moodle token renewal with the stored password stops at the guard")
    func moodleTokenRefresh() async {
        let keychain = MemoryKeychain.signedIn(withMoodleToken: false)
        await withExclusiveRealDefaults { () async -> Void in
            let blocked = await SchoolNetworkGuard.capturing {
                await SecureStore.$sharedForTesting.withValue(keychain) { () async -> Void in
                    _ = await #expect(throws: (any Error).self) {
                        try await MoodleTokenService.shared.refreshTokenIfNeeded()
                    }
                }
            }

            #expect(blocked.map(\.seam) == ["Moodle token harvest"])
        }
    }

    @Test("the library sign-in stops at the guard")
    func librarySignIn() async {
        let blocked = await SchoolNetworkGuard.capturing {
            _ = await #expect(throws: (any Error).self) {
                try await LibraryService.login(username: "B11000000", password: "password")
            }
        }

        #expect(blocked.map(\.seam) == ["library sign-in"])
        #expect(blocked.map(\.target) == ["POST api.lib.ntust.edu.tw/v1/passport/login"])
    }

    @Test("the SSO probe and the automatic SSO sign-in stop at the guard")
    func ssoProbeAndAutomaticSignIn() async throws {
        try #require(Self.firstAskedToLoad(NTUSTSessionManager.shared.session.configuration) == SchoolNetworkGuard.self)
        let auth = AuthService(keychainHasCredentials: { false }, notificationCenter: NotificationCenter())
        let keychain = MemoryKeychain.signedIn()

        await withExclusiveRealDefaults { () async -> Void in
            var signedIn = true
            let blocked = await SchoolNetworkGuard.capturing {
                signedIn = await SecureStore.$sharedForTesting.withValue(keychain) { () async -> Bool in
                    await auth.ensureAuthenticated(for: testSignIn)
                }
            }

            #expect(!signedIn)
            #expect(blocked.map(\.seam) == ["SSO probe or sign-in page", "SSO probe or sign-in page"])
        }
    }

    #if os(iOS)
    @Test("the School Mail client fails the test and connects to nothing")
    func schoolMailClient() async {
        let account = MailAccountManager(
            prefs: InMemoryMailPreferences(),
            credentials: MailCredentialStore(storage: InMemoryMailSecretStorage()),
            cache: SchoolMailTestDoubles.temporaryCache()
        )

        await withKnownIssue {
            await account.login(studentID: "B11000000", password: "password")
        } matching: { issue in
            issue.comments.contains { $0.rawValue.contains(RefusingMailClient.seam) }
        }

        #expect(!account.isLoggedIn)
        #expect(account.loginError != nil)
    }
    #endif
}
