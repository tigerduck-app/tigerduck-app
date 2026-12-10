import os

nonisolated extension BackendAuth {
    private static let registered = OSAllocatedUnfairLock<BackendAuth?>(initialState: nil)

    private static var current: BackendAuth? { registered.withLock { $0 } }

    /// The signed-in account's session, for a store built before the app's token manager is.
    static let account = BackendAuth(
        header: { await current?.header() },
        recover: { refused, code, signIn in await current?.recover(refused, code, signIn) ?? false }
    )

    static func registerAccount(_ auth: BackendAuth) {
        registered.withLock { $0 = auth }
    }
}
