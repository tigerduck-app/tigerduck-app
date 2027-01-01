#if os(iOS)
import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct WatchLibraryQRReplyTests {
    @Test func aCodeFetchedAcrossASignOutReachesNeitherTheCacheNorTheWatch() async {
        let cache = LibraryQRCache()
        let account = AccountSession()

        let reply = await WatchSyncCoordinator.libraryQRReply(cache: cache, account: account) {
            account.endSignIn()
            return "departing-code"
        }

        #expect(reply[WatchWireFormat.LibraryQRKey.payload] == nil)
        #expect(reply[WatchWireFormat.LibraryQRKey.error] != nil)
        #expect(cache.reusable() == nil)
    }

    @Test func aCodeFetchedForTheSameAccountIsCachedAndSent() async {
        let cache = LibraryQRCache()

        let reply = await WatchSyncCoordinator.libraryQRReply(cache: cache, account: AccountSession()) { "code" }

        #expect(reply[WatchWireFormat.LibraryQRKey.payload] as? String == "code")
        #expect(cache.reusable() == "code")
    }

    @Test("a reply with an error says whether the phone asked the library", arguments: [
        (LibraryServiceError.credentialsNotFound, false), (.networkError(URLError(.notConnectedToInternet)), false),
        (.networkError(URLError(.timedOut)), true), (.loginFailed("no"), true), (.qrGenerationFailed("no"), true),
    ])
    func errorsSayWhoWasAsked(error: LibraryServiceError, asked: Bool) async throws {
        try await LibrarySignInTests.withStoredAccount { _ in
            let cache = LibraryQRCache()
            let reply = await WatchSyncCoordinator.libraryQRReply(cache: cache, account: AccountSession()) { throw error }
            #expect(reply[WatchWireFormat.LibraryQRKey.askedLibrary] as? Bool == asked)
            #expect(reply[WatchWireFormat.LibraryQRKey.error] != nil)
        }
    }
}
#endif
