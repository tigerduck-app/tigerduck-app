#if os(iOS)
import CoreGraphics
import Foundation
import Testing
@testable import TigerDuck

struct SnowFieldTests {
    private struct SplitMix: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private static let phone = CGSize(width: 393, height: 852)

    private static func run(_ field: inout SnowField, seconds: Double, toward angle: CGFloat, random: inout SplitMix) {
        for _ in 0..<Int(seconds * 60) { _ = field.step(by: 1.0 / 60, toward: angle, using: &random) }
    }

    @Test func aStartingFallBeginsAtTheTop() {
        var random = SplitMix(state: 1)
        var field = SnowField(size: Self.phone)
        field.emitting = true
        Self.run(&field, seconds: 2, toward: 0, random: &random)
        #expect(!field.isEmpty)
        let lowest = field.flakes.map(\.position.y).max() ?? 0
        #expect(lowest < 250)
    }

    @Test func aStoppedFallEmptiesOnceEveryFlakeLeaves() {
        var random = SplitMix(state: 2)
        var field = SnowField(size: Self.phone)
        field.emitting = true
        Self.run(&field, seconds: 40, toward: 0, random: &random)
        let falling = field.flakes.count
        field.emitting = false
        Self.run(&field, seconds: 1, toward: 0, random: &random)
        #expect(field.flakes.count <= falling)
        #expect(!field.isEmpty)
        Self.run(&field, seconds: 60, toward: 0, random: &random)
        #expect(field.isEmpty)
    }

    @Test func turningGravityBendsAFlakeInsteadOfMovingIt() {
        var random = SplitMix(state: 3)
        var field = SnowField(size: Self.phone)
        field.emitting = true
        Self.run(&field, seconds: 3, toward: 0, random: &random)
        field.emitting = false
        let before = field.flakes
        let gone = field.step(by: 1.0 / 60, toward: SnowField.steepest, using: &random)
        let kept = before.indices.filter { !gone.contains($0) }.map { before[$0] }
        for (old, new) in zip(kept, field.flakes) {
            let turned = abs(atan2(new.velocity.dx, new.velocity.dy) - atan2(old.velocity.dx, old.velocity.dy))
            #expect(turned < 0.05)
        }
        Self.run(&field, seconds: 4, toward: SnowField.steepest, random: &random)
        let headings = field.flakes.map { atan2($0.velocity.dx, $0.velocity.dy) }
        let mean = headings.reduce(0, +) / CGFloat(headings.count)
        #expect(abs(mean - SnowField.steepest) < 0.15)
    }

    @Test func aStepReturnsTheLeavingFlakesByTheirIndexBeforeItAndKeepsTheRestInOrder() {
        var random = SplitMix(state: 6)
        var field = SnowField(size: Self.phone)
        field.emitting = true
        Self.run(&field, seconds: 30, toward: 0.3, random: &random)
        var sawLeaving = false
        for _ in 0..<600 {
            let before = field.flakes
            let gone = field.step(by: 1.0 / 60, toward: 0.3, using: &random)
            sawLeaving = sawLeaving || !gone.isEmpty
            let kept = before.indices.filter { !gone.contains($0) }
            #expect(field.flakes.count >= kept.count)
            for (position, index) in kept.enumerated() {
                #expect(field.flakes[position].swayPhase == before[index].swayPhase)
            }
        }
        #expect(sawLeaving)
    }

    @Test func aFlakePastASideAndHeadingAwayLeaves() {
        var random = SplitMix(state: 7)
        var field = SnowField(size: Self.phone)
        field.emitting = true
        Self.run(&field, seconds: 60, toward: SnowField.steepest, random: &random)
        let outside = field.flakes.filter { $0.position.x > Self.phone.width + SnowField.margin && $0.velocity.dx > 0 }
        #expect(outside.isEmpty)
    }

    @Test func aLeaningFallStillCoversTheUpwindEdge() {
        var random = SplitMix(state: 4)
        var field = SnowField(size: Self.phone)
        field.emitting = true
        Self.run(&field, seconds: 60, toward: 0.5, random: &random)
        let upwind = field.flakes.filter {
            (0..<40).contains($0.position.x) && (300..<600).contains($0.position.y)
        }
        #expect(!upwind.isEmpty)
    }

    @Test func lowPowerHalvesTheFlakes() {
        var full = SnowField(size: Self.phone)
        var thin = SnowField(size: Self.phone)
        full.emitting = true
        thin.emitting = true
        thin.density = 0.5
        var first = SplitMix(state: 5)
        var second = SplitMix(state: 5)
        Self.run(&full, seconds: 20, toward: 0, random: &first)
        Self.run(&thin, seconds: 20, toward: 0, random: &second)
        let ratio = Double(thin.flakes.count) / Double(full.flakes.count)
        #expect((0.4...0.6).contains(ratio))
    }
}
#endif
