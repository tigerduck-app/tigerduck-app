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

    @Test("a pull taps every twentieth of the way, and again when it is eased off and pulled back")
    func everyStepTaps() {
        #expect(Self.taps([0.04, 0.06, 0.11, 0.16, 0.9]) == [1, 2, 3, 18])
        #expect(Self.taps([0.9, 0.1, 0.9]) == [18, 18])
        #expect(Self.taps([0.51, 0.46, 0.51, 1, 0.94, 1]) == [10, 10, 20, 20])
    }

    @Test("a finger resting on a step's edge does not tap over and over")
    func aTremblingFingerTapsOnce() {
        #expect(Self.taps([0.501, 0.499, 0.501, 0.48, 0.502, 1, 0.99, 1]) == [10, 20])
    }

    @Test("a pull let go starts from no step")
    func releaseResets() {
        #expect(PullRefresh.step(after: 7, at: 0) == 0)
    }
}
