import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct RefreshTriggerTests {
    private static func demoAuth() -> AuthService {
        let signIns = SignInSeries()
        signIns.startDemo()
        return AuthService(
            session: AccountSession(signIns: signIns), keychainHasCredentials: { false },
            notificationCenter: NotificationCenter()
        )
    }

    @Test("a pull during Home's running refresh waits for it rather than ending at once")
    func homePullWaitsForTheRunningRefresh() async {
        let auth = Self.demoAuth()
        let home = HomeViewModel()
        let running = home.triggerRefresh(authService: auth)
        #expect(home.triggerRefresh(authService: auth) == running)
        await running.value
        let next = home.triggerRefresh(authService: auth)
        #expect(next != running)
        await next.value
    }
}
