import CoreMotion
import SpriteKit
import SwiftUI
import UIKit

struct Snowfall: UIViewRepresentable {
    let emitting: Bool
    let dark: Bool
    let onEmpty: () -> Void

    func makeUIView(context: Context) -> SnowfallView { SnowfallView() }

    func updateUIView(_ view: SnowfallView, context: Context) {
        view.snow.dark = dark
        view.snow.onEmpty = onEmpty
        view.emitting = emitting
    }
}

/// SpriteKit draws every flake in one batch; `SnowField` moves them.
final class SnowfallView: SKView {
    fileprivate let snow = SnowScene()
    var emitting = false {
        didSet {
            snow.field.emitting = emitting
            if emitting { resume() }
        }
    }

    private let motion = CMMotionManager()
    /// The fall's lean from straight down with the phone upright, in radians toward the right.
    private static let wind: CGFloat = 0.14

    override init(frame: CGRect) {
        super.init(frame: frame)
        allowsTransparency = true
        backgroundColor = .clear
        isUserInteractionEnabled = false
        ignoresSiblingOrder = true
        snow.scaleMode = .resizeFill
        snow.backgroundColor = .clear
        snow.gravity = { [weak self] seconds in
            Self.wind + 0.05 * sin(seconds * 2 * .pi / 9) + (self?.tilt() ?? 0)
        }
        snow.finished = { [weak self] in self?.rest() }
        presentScene(snow)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        guard let scene = window?.windowScene else { return rest() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(resume), name: UIScene.didActivateNotification, object: scene
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(rest), name: UIScene.willDeactivateNotification, object: scene
        )
        resume()
    }

    @objc private func resume() {
        guard window != nil, emitting || !snow.field.isEmpty else { return }
        preferredFramesPerSecond = ProcessInfo.processInfo.isLowPowerModeEnabled ? 30 : 60
        snow.field.density = ProcessInfo.processInfo.isLowPowerModeEnabled ? 0.5 : 1
        isPaused = false
        if !motion.isDeviceMotionActive, motion.isDeviceMotionAvailable {
            motion.deviceMotionUpdateInterval = 1.0 / 30
            motion.startDeviceMotionUpdates()
        }
    }

    @objc private func rest() {
        isPaused = true
        motion.stopDeviceMotionUpdates()
    }

    /// The ground's direction from the screen's down, in radians toward the right; near zero lying flat.
    private func tilt() -> CGFloat {
        guard let gravity = motion.deviceMotion?.gravity else { return 0 }
        let (right, down): (Double, Double) = switch window?.windowScene?.effectiveGeometry.interfaceOrientation {
        case .portraitUpsideDown: (-gravity.x, gravity.y)
        case .landscapeLeft: (gravity.y, gravity.x)
        case .landscapeRight: (-gravity.y, -gravity.x)
        default: (gravity.x, -gravity.y)
        }
        return CGFloat(atan2(right, abs(down) + 0.35))
    }
}

private final class SnowScene: SKScene {
    var field = SnowField(size: .zero)
    var dark = true {
        didSet { if dark != oldValue { restyle() } }
    }
    var gravity: (CGFloat) -> CGFloat = { _ in 0 }
    var onEmpty: () -> Void = {}
    var finished: () -> Void = {}

    private var sprites: [SKSpriteNode] = []
    private var lastUpdate: TimeInterval?
    private var random = SystemRandomNumberGenerator()

    private struct Look {
        let scale: CGFloat
        let alpha: CGFloat
    }

    /// Over a light page the flakes are fainter and the nearest smaller, since they cross dark text.
    private static func looks(dark: Bool) -> [Look] {
        [
            Look(scale: 0.08, alpha: dark ? 0.175 : 0.25),
            Look(scale: 0.15, alpha: dark ? 0.3 : 0.35),
            Look(scale: dark ? 0.28 : 0.22, alpha: dark ? 0.45 : 0.4),
        ]
    }

    private static let flakeSide: CGFloat = 48

    private static func flake(_ stops: [(color: CGColor, at: CGFloat)]) -> SKTexture {
        let side = Int(flakeSide)
        let space = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let gradient = CGGradient(
            colorsSpace: space, colors: stops.map(\.color) as CFArray, locations: stops.map(\.at)
        ) else { return SKTexture() }
        let center = CGPoint(x: side / 2, y: side / 2)
        context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center,
                                   endRadius: flakeSide / 2, options: [])
        guard let image = context.makeImage() else { return SKTexture() }
        return SKTexture(cgImage: image)
    }

    private static func rgb(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat) -> CGColor {
        CGColor(red: red / 255, green: green / 255, blue: blue / 255, alpha: alpha)
    }

    private static let darkFlake = flake([
        (rgb(236, 242, 255, 1), 0), (rgb(236, 242, 255, 0.85), 0.35), (rgb(236, 242, 255, 0.4), 0.6),
        (rgb(236, 242, 255, 0), 1),
    ])
    /// White would vanish on a light page, so the flake there is a cool gray-blue.
    private static let lightFlake = flake([
        (rgb(172, 186, 208, 0.9), 0), (rgb(182, 194, 214, 0.65), 0.5), (rgb(194, 205, 222, 0.25), 0.8),
        (rgb(194, 205, 222, 0), 1),
    ])

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        field.size = size
    }

    override func update(_ currentTime: TimeInterval) {
        let interval = lastUpdate.map { currentTime - $0 } ?? 0
        lastUpdate = currentTime
        let gone = field.step(by: interval, toward: gravity(CGFloat(currentTime)), using: &random)
        for index in gone { sprites[index].removeFromParent() }
        sprites.remove(atOffsets: gone)
        let looks = Self.looks(dark: dark)
        while sprites.count < field.flakes.count {
            let sprite = SKSpriteNode(texture: dark ? Self.darkFlake : Self.lightFlake)
            style(sprite, as: field.flakes[sprites.count], looks: looks)
            addChild(sprite)
            sprites.append(sprite)
        }
        for (sprite, flake) in zip(sprites, field.flakes) {
            sprite.position = CGPoint(x: flake.position.x, y: size.height - flake.position.y)
        }
        if !field.emitting, field.isEmpty {
            lastUpdate = nil
            finished()
            onEmpty()
        }
    }

    private func restyle() {
        let looks = Self.looks(dark: dark)
        for (sprite, flake) in zip(sprites, field.flakes) {
            sprite.texture = dark ? Self.darkFlake : Self.lightFlake
            style(sprite, as: flake, looks: looks)
        }
    }

    private func style(_ sprite: SKSpriteNode, as flake: SnowField.Flake, looks: [Look]) {
        let look = looks[flake.depth]
        let side = Self.flakeSide * look.scale * flake.sizeFactor
        sprite.size = CGSize(width: side, height: side)
        sprite.alpha = min(max(look.alpha + flake.alphaOffset, 0.05), 1)
    }
}
