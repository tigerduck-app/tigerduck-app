import CoreFoundation
import Testing
@testable import TigerDuck

@MainActor
struct PullRefreshStepTests {
    @Test("a pull taps once per new step and not again on the way back")
    func stepsOnlyGrow() {
        var step = 0
        var taps: [Int] = []
        for progress in [0.05, 0.12, 0.19, 0.35, 0.28, 0.31, 0.5, 1] as [CGFloat] {
            let next = PullRefresh.step(after: step, at: progress)
            if next > step, next < PullRefresh.steps { taps.append(next) }
            step = next
        }
        #expect(taps == [1, 3, 5])
        #expect(step == PullRefresh.steps)
    }

    @Test("a pull let go starts from no step")
    func releaseResets() {
        #expect(PullRefresh.step(after: 7, at: 0) == 0)
    }
}
