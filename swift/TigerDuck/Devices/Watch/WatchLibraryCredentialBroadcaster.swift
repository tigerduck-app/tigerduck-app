import Foundation
import WatchConnectivity
import os

@MainActor
final class WatchLibraryCredentialBroadcaster {

    static let shared = WatchLibraryCredentialBroadcaster()

    private let session: WatchSessionPushing
    private let defaults: UserDefaults
    private let logger = Logger(
        subsystem: "org.ntust.app.TigerDuck",
        category: "watch.credBroadcast"
    )

    private enum DefaultsKey {
        static let epoch = "watchLibraryCredEpoch"
        static let wiped = "watchLibraryCredWiped"
    }

    init(
        session: WatchSessionPushing? = nil,
        defaults: UserDefaults? = nil
    ) {
        self.session = session ?? WCSession.default
        self.defaults = defaults ?? AppUserDefaults.suite(AppUserDefaults.appGroupIdentifier) ?? .standard
    }

    func broadcastSet(username: String, password: String) {
        send(credential(username: username, password: password, epoch: nextEpoch(wiped: false)))
    }

    func broadcastWipe() {
        send(newWipe())
    }

    func newWipe() -> WatchLibraryCredentialPayload {
        wipe(epoch: nextEpoch(wiped: true))
    }

    func republish() {
        send(republished(username: LibraryService.storedUsername, password: LibraryService.storedPasswordIfAvailable()))
    }

    /// The stored credential, or without one the last wipe, for a watch that could not apply it, such
    /// as a locked one. A watch that did drops the repeat by its epoch.
    func republished(username: String?, password: String?) -> WatchLibraryCredentialPayload? {
        if let username, let password {
            return credential(username: username, password: password, epoch: republishEpoch())
        }
        guard defaults.bool(forKey: DefaultsKey.wiped) else { return nil }
        return wipe(epoch: defaults.integer(forKey: DefaultsKey.epoch))
    }

    private func wipe(epoch: Int) -> WatchLibraryCredentialPayload {
        WatchLibraryCredentialPayload(
            kind: .wipe,
            credEpoch: epoch,
            issuedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
    }

    /// The demo account's credential goes with its code, which the watch shows without signing in;
    /// nil for the demo's when the fixture has no code.
    func credential(username: String, password: String, epoch: Int) -> WatchLibraryCredentialPayload? {
        let isDemo = DemoFixture.isDemoLibrary(username, password)
        let code = isDemo ? DemoFixture.bundled?.libraryQr?.content : nil
        guard !isDemo || code != nil else { return nil }
        return WatchLibraryCredentialPayload(
            kind: .set,
            credEpoch: epoch,
            issuedAtMs: Int64(Date().timeIntervalSince1970 * 1000),
            username: username,
            password: password,
            code: code
        )
    }

    func nextEpoch(wiped: Bool) -> Int {
        let next = defaults.integer(forKey: DefaultsKey.epoch) + 1
        defaults.set(next, forKey: DefaultsKey.epoch)
        defaults.set(wiped, forKey: DefaultsKey.wiped)
        return next
    }

    private func republishEpoch() -> Int {
        let current = defaults.integer(forKey: DefaultsKey.epoch)
        if current > 0 { return current }
        let bootstrapped = 1
        defaults.set(bootstrapped, forKey: DefaultsKey.epoch)
        return bootstrapped
    }

    private func send(_ payload: WatchLibraryCredentialPayload?) {
        guard let payload else { return }
        let json: String
        do {
            json = try payload.encodedJSON()
        } catch {
            logger.error("payload encode failed: \(error.localizedDescription)")
            return
        }
        let userInfo: [String: Any] = [
            WatchWireFormat.LibraryCredentialKey.kind: WatchWireFormat.UserInfoKind.libraryCredential,
            WatchWireFormat.LibraryCredentialKey.payload: json,
        ]
        // Always queue transferUserInfo (durable, FIFO), so an apply that fails on the watch,
        // like a wipe on a locked keychain, runs again; sendMessage confirms transport only. If
        // reachable, also sendMessage for speed; the epoch guard drops the duplicate.
        _ = session.transferUserInfo(userInfo)
        if session.isReachable {
            session.sendMessage(userInfo, replyHandler: nil) { [weak self] error in
                // sendMessage's error handler fires on a background queue;
                // hop to MainActor so we don't cross self's actor isolation.
                Task { @MainActor [weak self] in
                    self?.logger.error(
                        "sendMessage failed: \(error.localizedDescription); transferUserInfo will still deliver"
                    )
                }
            }
        }
    }
}
