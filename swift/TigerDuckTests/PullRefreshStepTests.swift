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

    @Test("a pull taps every hundredth of the way, and again when it is eased off and pulled back")
    func everyStepTaps() {
        #expect(Self.taps([0.005, 0.015, 0.025, 0.105]) == [1, 2, 10])
        #expect(Self.taps([0.905, 0.105, 0.905]) == [90, 90])
        #expect(Self.taps([0.505, 0.485, 0.505, 1, 0.985, 1]) == [50, 50, 100, 100])
    }

    @Test("a finger resting on a step's edge does not tap over and over")
    func aTremblingFingerTapsOnce() {
        #expect(Self.taps([0.5005, 0.4995, 0.5005, 0.496, 0.502, 1, 0.996, 1]) == [50, 100])
    }

    @Test("a pull let go starts from no step")
    func releaseResets() {
        #expect(PullRefresh.step(after: 7, at: 0) == 0)
    }
}
