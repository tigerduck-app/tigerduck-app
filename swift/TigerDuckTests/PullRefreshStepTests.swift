import CoreFoundation
import Testing
@testable import TigerDuck

@MainActor
struct PullRefreshStepTests {
    private static func taps(_ pull: [CGFloat]) -> [Int] {
        var step = 0
        return pull.compactMap { progress in
            let next = PullRefresh.step(after: step, at: progress)
            defer { step = next }
            return next > step ? next : nil
        }
    }

    @Test("a pull taps every fiftieth of the way, and again when it is eased off and pulled back")
    func everyStepTaps() {
        #expect(Self.taps([0.01, 0.03, 0.05, 0.21]) == [1, 2, 10])
        #expect(Self.taps([0.91, 0.11, 0.91]) == [45, 45])
        #expect(Self.taps([0.51, 0.47, 0.51, 1, 0.97, 1]) == [25, 25, 50, 50])
    }

    @Test("a finger resting on a step's edge does not tap over and over")
    func aTremblingFingerTapsOnce() {
        #expect(Self.taps([0.501, 0.499, 0.501, 0.492, 0.504, 1, 0.992, 1]) == [25, 50])
    }

    @Test("a pull let go starts from no step")
    func releaseResets() {
        #expect(PullRefresh.step(after: 7, at: 0) == 0)
    }
}
