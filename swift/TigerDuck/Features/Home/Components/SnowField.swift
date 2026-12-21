import CoreGraphics
import Foundation

/// Falling snow as air drag pulling each flake toward its own terminal velocity along gravity, so a
/// change in gravity's direction bends every flake's path where it is instead of turning the fall.
/// Positions are in points from the screen's top left.
nonisolated struct SnowField {
    struct Depth {
        /// Flakes a second across 393 points of spawn width.
        let rate: Double
        let pointsPerSecond: CGFloat
    }

    struct Flake: Equatable {
        var position: CGPoint
        var velocity: CGVector
        let depth: Int
        let pointsPerSecond: CGFloat
        /// This flake's own heading off gravity, in radians.
        let heading: CGFloat
        let swayPointsPerSecond: CGFloat
        let swayHertz: CGFloat
        let swayPhase: CGFloat
        /// Against its depth's flake size.
        let sizeFactor: CGFloat
        /// Added to its depth's opacity.
        let alphaOffset: CGFloat
    }

    static let depths = [
        Depth(rate: 12, pointsPerSecond: 26),
        Depth(rate: 8, pointsPerSecond: 44),
        Depth(rate: 2.5, pointsPerSecond: 78),
    ]
    static let dragSeconds: CGFloat = 0.9
    static let gravityTurnSeconds: CGFloat = 0.25
    static let steepest: CGFloat = 0.7
    static let mostPhoneWidths: CGFloat = 2.2
    static let margin: CGFloat = 24
    static let longestStep: TimeInterval = 0.1

    var size: CGSize
    var emitting = false
    /// 1 for the full fall, 0.5 in Low Power Mode.
    var density: Double = 1
    private(set) var flakes: [Flake] = []
    /// Gravity's direction from the screen's down, in radians toward the right.
    private(set) var gravityAngle: CGFloat
    private var seconds: CGFloat = 0
    private var owed = [Double](repeating: 0, count: SnowField.depths.count)

    init(size: CGSize, gravityAngle: CGFloat = 0) {
        self.size = size
        self.gravityAngle = gravityAngle
    }

    var isEmpty: Bool { flakes.isEmpty }

    /// Advances the fall with gravity turning toward `target`, and returns the indices, before this
    /// step, of the flakes that left the screen. New flakes are appended after the kept ones.
    mutating func step(
        by interval: TimeInterval, toward target: CGFloat, using random: inout some RandomNumberGenerator
    ) -> IndexSet {
        let dt = CGFloat(min(max(interval, 0), Self.longestStep))
        guard dt > 0, size.width > 0, size.height > 0 else { return [] }
        seconds += dt
        let goal = min(max(target, -Self.steepest), Self.steepest)
        gravityAngle += (goal - gravityAngle) * (1 - exp(-dt / Self.gravityTurnSeconds))
        let pull = 1 - exp(-dt / Self.dragSeconds)
        let reach = size.height * tan(Self.steepest) + Self.margin
        var gone = IndexSet()
        var keptCount = 0
        for index in flakes.indices {
            var flake = flakes[index]
            let terminal = terminalVelocity(of: flake)
            flake.velocity.dx += (terminal.dx - flake.velocity.dx) * pull
            flake.velocity.dy += (terminal.dy - flake.velocity.dy) * pull
            flake.position.x += flake.velocity.dx * dt
            flake.position.y += flake.velocity.dy * dt
            if hasLeft(flake, reach: reach) {
                gone.insert(index)
            } else {
                flakes[keptCount] = flake
                keptCount += 1
            }
        }
        flakes.removeLast(flakes.count - keptCount)
        if emitting { spawn(over: dt, using: &random) }
        return gone
    }

    /// Below the screen, past a side and heading away from it, or too far out to the side to return.
    private func hasLeft(_ flake: Flake, reach: CGFloat) -> Bool {
        let x = flake.position.x
        return flake.position.y > size.height + Self.margin || x < -reach || x > size.width + reach
            || (x < -Self.margin && flake.velocity.dx < 0) || (x > size.width + Self.margin && flake.velocity.dx > 0)
    }

    /// Where the flake's velocity settles under the current gravity, swaying across it.
    func terminalVelocity(of flake: Flake) -> CGVector {
        let angle = gravityAngle + flake.heading
        let sway = flake.swayPointsPerSecond * sin(2 * .pi * flake.swayHertz * seconds + flake.swayPhase)
        return CGVector(
            dx: sin(angle) * flake.pointsPerSecond + cos(angle) * sway,
            dy: cos(angle) * flake.pointsPerSecond - sin(angle) * sway
        )
    }

    /// The span above the screen that flakes start from: wide enough upwind that a leaning fall
    /// still reaches the whole screen.
    var spawnSpan: ClosedRange<CGFloat> {
        let lean = size.height * tan(gravityAngle)
        return (min(0, -lean) - Self.margin)...(max(size.width, size.width - lean) + Self.margin)
    }

    private mutating func spawn(over dt: CGFloat, using random: inout some RandomNumberGenerator) {
        let span = spawnSpan
        let screens = Double(min(size.width / 393, Self.mostPhoneWidths) * (span.upperBound - span.lowerBound) / size.width)
        for (depthIndex, depth) in Self.depths.enumerated() {
            owed[depthIndex] += depth.rate * density * screens * Double(dt)
            while owed[depthIndex] >= 1 {
                owed[depthIndex] -= 1
                var flake = Flake(
                    position: CGPoint(x: .random(in: span, using: &random), y: -Self.margin),
                    velocity: .zero,
                    depth: depthIndex,
                    pointsPerSecond: depth.pointsPerSecond * .random(in: 0.65...1.35, using: &random),
                    heading: .random(in: -CGFloat.pi / 18...CGFloat.pi / 18, using: &random),
                    swayPointsPerSecond: depth.pointsPerSecond * .random(in: 0.08...0.25, using: &random),
                    swayHertz: .random(in: 0.15...0.45, using: &random),
                    swayPhase: .random(in: 0...(2 * .pi), using: &random),
                    sizeFactor: .random(in: 0.2...1.8, using: &random),
                    alphaOffset: .random(in: -0.2...0.2, using: &random)
                )
                flake.velocity = terminalVelocity(of: flake)
                flakes.append(flake)
            }
        }
    }
}
