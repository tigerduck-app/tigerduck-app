import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct LoadingRevealClockTests {
    @Test func rowsGetNoOrderWithoutASkeleton() {
        #expect(LoadingRevealClock(wait: {}).claim() == nil)
    }

    @Test func rowsAfterASkeletonGetTheirOrderUntilTheWindowEnds() async throws {
        let clock = LoadingRevealClock(wait: {})
        clock.arm()
        #expect(clock.claim() == 0)
        #expect(clock.claim() == 1)
        try await waitUntil(timeout: .seconds(5)) { !clock.isArmed }
        #expect(clock.claim() == nil)
    }

    @Test("a skeleton that goes with no row after it, as on a failure, ends the reveal")
    func aSkeletonLeavingWithoutRowsEndsIt() async throws {
        let clock = LoadingRevealClock(wait: {})
        clock.arm()
        clock.skeletonLeft()
        try await waitUntil(timeout: .seconds(5)) { !clock.isArmed }
        #expect(clock.claim() == nil)
    }

    @Test("a skeleton shown again, as on a retry, is not ended by the earlier window")
    func aSkeletonShownAgainKeepsItsOwnWindow() async throws {
        let clock = LoadingRevealClock(wait: { try? await Task.sleep(for: .milliseconds(50)) })
        clock.arm()
        #expect(clock.claim() == 0)
        clock.arm()
        try await Task.sleep(for: .milliseconds(300))
        #expect(clock.isArmed)
        #expect(clock.claim() == 0)
    }
}
