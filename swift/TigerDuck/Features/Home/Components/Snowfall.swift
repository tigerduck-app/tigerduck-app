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

    private static func looks(dark: Bool) -> [Look] {
        [
            Look(scale: 0.075, alpha: dark ? 0.3 : 0.35),
            Look(scale: 0.105, alpha: dark ? 0.45 : 0.5),
            Look(scale: 0.14, alpha: 0.6),
        ]
    }

    private static let flakeSide: CGFloat = 48

    /// Lumps of grains, each an ellipse around `x` and `y` with radii `a` and `b`, in shares of a flake's side.
    private static let shapes: [[(x: CGFloat, y: CGFloat, a: CGFloat, b: CGFloat)]] = [
        [(0.42, 0.52, 0.27, 0.18), (0.62, 0.44, 0.2, 0.16)],
        [(0.44, 0.4, 0.22, 0.19), (0.6, 0.36, 0.15, 0.13), (0.42, 0.6, 0.15, 0.17), (0.56, 0.52, 0.16, 0.14)],
        [(0.36, 0.52, 0.17, 0.16), (0.53, 0.45, 0.2, 0.18), (0.69, 0.56, 0.15, 0.13)],
        [(0.44, 0.38, 0.17, 0.2), (0.48, 0.56, 0.2, 0.17), (0.62, 0.62, 0.15, 0.12)],
        [(0.5, 0.42, 0.21, 0.15), (0.36, 0.56, 0.16, 0.11), (0.64, 0.57, 0.17, 0.12), (0.5, 0.54, 0.16, 0.11)],
        [(0.46, 0.5, 0.2, 0.25), (0.58, 0.38, 0.16, 0.15)],
    ]

    /// Every shape side by side in one image, which lets SpriteKit draw all flakes in one batch.
    private static func flakes(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> [SKTexture] {
        let size = CGSize(width: flakeSide * CGFloat(shapes.count), height: flakeSide)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let sheet = SKTexture(image: UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            let color = CGColor(red: red / 255, green: green / 255, blue: blue / 255, alpha: 1)
            // Only the shadows land on the image: a blurred copy of each lump, without its hard edge.
            context.setShadow(offset: CGSize(width: size.width, height: 0), blur: 5, color: color)
            context.setFillColor(color)
            for (index, grains) in shapes.enumerated() {
                let lump = CGMutablePath()
                for grain in grains {
                    lump.addEllipse(in: CGRect(
                        x: (CGFloat(index) + grain.x - grain.a) * flakeSide - size.width, y: (grain.y - grain.b) * flakeSide,
                        width: 2 * grain.a * flakeSide, height: 2 * grain.b * flakeSide
                    ))
                }
                context.addPath(lump)
                context.fillPath()
            }
        })
        return shapes.indices.map { index in
            let share = 1 / CGFloat(shapes.count)
            return SKTexture(rect: CGRect(x: CGFloat(index) * share, y: 0, width: share, height: 1), in: sheet)
        }
    }

    private static let darkFlakes = flakes(236, 242, 255)
    /// White would vanish on a light page, so the flakes there are a cool gray-blue.
    private static let lightFlakes = flakes(172, 186, 208)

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
            let sprite = SKSpriteNode()
            style(sprite, as: field.flakes[sprites.count], looks: looks)
            addChild(sprite)
            sprites.append(sprite)
        }
        for (sprite, flake) in zip(sprites, field.flakes) {
            sprite.position = CGPoint(x: flake.position.x, y: size.height - flake.position.y)
            sprite.zRotation = field.rotation(of: flake)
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
            style(sprite, as: flake, looks: looks)
        }
    }

    private func style(_ sprite: SKSpriteNode, as flake: SnowField.Flake, looks: [Look]) {
        let look = looks[flake.depth]
        let flakes = dark ? Self.darkFlakes : Self.lightFlakes
        sprite.texture = flakes[Int(flake.shape * CGFloat(flakes.count))]
        let side = Self.flakeSide * look.scale * flake.sizeFactor
        sprite.size = CGSize(width: side, height: side)
        sprite.alpha = min(max(look.alpha + flake.alphaOffset, 0.05), 1)
    }
}
