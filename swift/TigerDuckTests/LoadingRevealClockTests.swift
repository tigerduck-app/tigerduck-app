import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct LoadingRevealClockTests {
    @Test func rowsDoNotFadeWithoutASkeleton() {
        let clock = LoadingRevealClock(wait: {})
        clock.endSoon()
        #expect(!clock.isArmed)
    }

    @Test func rowsAfterASkeletonFadeUntilTheWindowEnds() async throws {
        let clock = LoadingRevealClock(wait: {})
        clock.arm()
        clock.endSoon()
        #expect(clock.isArmed)
        try await waitUntil(timeout: .seconds(5)) { !clock.isArmed }
    }

    @Test("a row further below the skeleton's top fades in later, up to a limit")
    func lowerRowsStartLater() {
        let clock = LoadingRevealClock(wait: {})
        clock.origin = 100
        let delays = [80, 100, 220, 400, 1000].map { clock.delay(forTop: $0) }
        #expect(delays[0] == 0 && delays[1] == 0)
        #expect(delays[1] < delays[2] && delays[2] < delays[3])
        #expect(abs(delays[4] - 0.3) < 0.001)
    }

    @Test("a skeleton that goes with no row after it, as on a failure, ends the reveal")
    func aSkeletonLeavingWithoutRowsEndsIt() async throws {
        let clock = LoadingRevealClock(wait: {})
        clock.arm()
        clock.endSoon()
        try await waitUntil(timeout: .seconds(5)) { !clock.isArmed }
    }

    @Test("a skeleton shown again, as on a retry, is not ended by the earlier window")
    func aSkeletonShownAgainKeepsItsOwnWindow() async throws {
        let clock = LoadingRevealClock(wait: { try? await Task.sleep(for: .milliseconds(50)) })
        clock.arm()
        clock.endSoon()
        clock.arm()
        try await Task.sleep(for: .milliseconds(300))
        #expect(clock.isArmed)
    }
}
