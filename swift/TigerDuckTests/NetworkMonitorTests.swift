import Foundation
import os
import Testing
@testable import TigerDuck

@MainActor
struct NetworkMonitorTests {
    private final class Indicator: LoadingIndicator {
        var loadingState: LoadingState = .idle
        var loadingStarts = 0
    }

    private static func monitor(
        satisfied: Bool, answers: NetworkMonitor.ProbeAnswer..., reachableLifetime: TimeInterval = 30
    ) -> NetworkMonitor {
        let left = OSAllocatedUnfairLock(initialState: answers)
        let monitor = NetworkMonitor(followsSystemPath: false, reachableLifetime: reachableLifetime) {
            left.withLock { $0.count > 1 ? $0.removeFirst() : $0[0] }
        }
        monitor.pathChanged(satisfied: satisfied)
        return monitor
    }

    @Test("while the system's path stays unsatisfied, the device is online for as long as requests get through")
    func aProbeOverrulesTheSystemPath() async {
        let monitor = Self.monitor(satisfied: false, answers: .reached, .unanswered, reachableLifetime: 0)
        #expect(!monitor.isConnected)

        #expect(await monitor.isReachable())
        #expect(monitor.isConnected)

        #expect(await !monitor.isReachable())
        #expect(!monitor.isConnected)
    }

    @Test("an unanswered probe leaves the system's path to decide, and a blocked one is offline either way", arguments: [
        (satisfied: false, answer: NetworkMonitor.ProbeAnswer.unanswered, reachable: false),
        (satisfied: true, answer: .unanswered, reachable: true),
        (satisfied: false, answer: .blocked, reachable: false),
        (satisfied: true, answer: .blocked, reachable: false),
    ])
    func whatEachAnswerMeans(satisfied: Bool, answer: NetworkMonitor.ProbeAnswer, reachable: Bool) async {
        let monitor = Self.monitor(satisfied: satisfied, answers: answer)

        #expect(await monitor.isReachable() == reachable)
        #expect(monitor.isConnected == satisfied)
    }

    @Test("a retry right after a failed probe asks again")
    func aFailedProbeIsNotKept() async {
        let monitor = Self.monitor(satisfied: true, answers: .blocked, .reached, .blocked)

        #expect(await !monitor.isReachable())
        #expect(await monitor.isReachable())
        #expect(await monitor.isReachable(), "an answer that got through is kept")
    }

    @Test("a path change while several callers wait has each of them ask again")
    func aPathChangeAsksAgain() async {
        let asked = StateSignal(0)
        let monitor = NetworkMonitor(followsSystemPath: false) { @MainActor in
            asked.value += 1
            guard asked.value == 1 else { return .reached }
            try? await AppClock.sleep(until: ContinuousClock.now + .seconds(60))
            return .unanswered
        }
        monitor.pathChanged(satisfied: false)
        let callers = (0..<2).map { _ in Task { await monitor.isReachable() } }
        await asked.wait(until: { $0 == 1 })
        await Task.yield()

        monitor.pathChanged(satisfied: true)

        for caller in callers { #expect(await caller.value) }
    }

    @Test("the network coming back refreshes once after a refresh without one, only while the app is in front")
    func theNetworkReturning() async {
        let network = Self.monitor(satisfied: false, answers: .unanswered)
        let indicator = Indicator()
        let refreshes = StateSignal(0)
        let retry = OfflineRetry(network: network, indicator: indicator) {
            refreshes.value += 1
            indicator.loadingState = .loading
        }
        func returnOfTheNetwork() async {
            network.pathChanged(satisfied: false)
            await Task.yield()
            network.pathChanged(satisfied: true)
            for _ in 0..<10 { await Task.yield() }
        }

        indicator.loadingState = .offline
        await returnOfTheNetwork()
        #expect(refreshes.value == 0, "in the background")

        retry.isInFront = true
        indicator.loadingState = .error("the school's server failed")
        await returnOfTheNetwork()
        #expect(refreshes.value == 0, "another error")

        indicator.loadingState = .offline
        await returnOfTheNetwork()
        await refreshes.wait(until: { $0 == 1 }, deadline: ContinuousClock.now + .seconds(10))
        await returnOfTheNetwork()
        #expect(refreshes.value == 1)
    }
}
