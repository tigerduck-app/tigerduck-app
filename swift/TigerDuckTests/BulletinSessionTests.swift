import Foundation
import Testing
@testable import TigerDuck

struct BulletinSessionTests {
    private static func client(_ base: URL, auth: BackendAuth) -> BulletinAPIClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        return BulletinAPIClient(baseURLProvider: { base }, session: URLSession(configuration: config), auth: auth)
    }

    private static func askEveryRoute(_ client: BulletinAPIClient, for signIn: SignIn) async -> [any Error] {
        var failures: [any Error] = []
        do { _ = try await client.listBulletins(for: signIn) } catch { failures.append(error) }
        do { _ = try await client.getBulletin(id: 7, for: signIn) } catch { failures.append(error) }
        do { _ = try await client.getTaxonomy(for: signIn) } catch { failures.append(error) }
        return failures
    }

    private static func isNotSignedIn(_ error: any Error) -> Bool {
        if case PushAPIError.notSignedIn = error { return true }
        return false
    }

    @Test("the list, a bulletin and the taxonomy are asked for with the session")
    func theBulletinRoutesCarryTheSession() async {
        let base = SettingsAPIStub.uniqueBaseURL()

        _ = await Self.askEveryRoute(Self.client(base, auth: .signedIn { "Bearer session" }), for: testSignIn)

        let sent = SettingsAPIStub.requests(under: base)
        #expect(sent.count == 3)
        #expect(sent.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer session" })
    }

    @Test("without a session, or for a sign-in that ended, no bulletin route is asked")
    func nothingIsSentWithoutASession() async {
        let base = SettingsAPIStub.uniqueBaseURL()

        let signedOut = await Self.askEveryRoute(Self.client(base, auth: .none), for: testSignIn)
        let ended = await Self.askEveryRoute(Self.client(base, auth: .signedIn { "Bearer session" }), for: endedTestSignIn)

        #expect(SettingsAPIStub.requests(under: base).isEmpty)
        #expect(signedOut.count == 3 && signedOut.allSatisfy(Self.isNotSignedIn))
        #expect(ended.count == 3 && ended.allSatisfy(Self.isNotSignedIn))
    }
}
