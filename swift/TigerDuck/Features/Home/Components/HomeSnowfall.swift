import CoreMotion
import Defaults
import SpriteKit
import SwiftUI
import UIKit

extension View {
    /// Snow falling over the app while Home shows and the portal turns snow on (`snow` in
    /// `GET /v4/app-home`, while the stored answer is fresh). It starts at the top; once Home is
    /// left or snow turns off, no new flake starts and the rest fall out of sight. Reduce Motion
    /// shows none.
    func snowfall(onHome: Bool) -> some View { modifier(SnowfallOverlay(onHome: onHome)) }

    /// The snow bank along Home's bottom, behind its content and the tab bar, fading in and out.
    /// Home opened from More, `embedded`, also starts the fall while it shows.
    func homeSnowBank(embedded: Bool) -> some View { modifier(HomeSnowBank(embedded: embedded)) }

    /// On a page other than Home, Home's snow bank fading out after the app leaves Home.
    func homeSnowBankFading(_ fades: Bool) -> some View { modifier(HomeSnowBankFading(fades: fades)) }
}

extension EnvironmentValues {
    @Entry fileprivate var homeSnowBankFade = HomeSnowBankFade()
    @Entry fileprivate var embeddedHomeShown: Binding<Bool> = .constant(false)
}

private struct HomeSnowBankFade: Equatable {
    var snowing = false
    var timesLeftHome = 0
}

private struct HomeSnowSwitch: DynamicProperty {
    @Default(.appHome) private var home
    @State private var ticker = MinuteTicker(interval: 60)

    var isOn: Bool {
        let _ = ticker.tick
        let _ = AppClockState.shared.version
        guard let home else { return false }
        return home.answer.snow && AppHomeCopy.shown.isFresh(storedAt: home.fetchedAt, now: AppClock.now())
    }
}

private struct SnowfallOverlay: ViewModifier {
    let onHome: Bool
    private let snow = HomeSnowSwitch()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var falling = false
    @State private var timesLeftHome = 0
    @State private var embeddedHomeShown = false

    func body(content: Content) -> some View {
        let home = onHome || embeddedHomeShown
        let emitting = home && snow.isOn && !reduceMotion
        content
            .environment(\.homeSnowBankFade, HomeSnowBankFade(snowing: snow.isOn, timesLeftHome: timesLeftHome))
            .environment(\.embeddedHomeShown, $embeddedHomeShown)
            .overlay {
                if falling, !reduceMotion {
                    Snowfall(emitting: emitting, dark: colorScheme == .dark) { falling = false }
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onChange(of: emitting, initial: true) { _, emitting in
                if emitting { falling = true }
            }
            .onChange(of: home) { wasHome, isHome in
                if wasHome, !isHome, snow.isOn { timesLeftHome += 1 }
            }
    }
}

private struct HomeSnowBankFading: ViewModifier {
    let fades: Bool
    @Environment(\.homeSnowBankFade) private var fade
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content.overlay {
            if fades, fade.snowing || fade.timesLeftHome > 0 {
                SnowBank(dark: colorScheme == .dark)
                    .frame(height: SnowBank.height)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .keyframeAnimator(initialValue: 0.0, trigger: fade.timesLeftHome) { bank, opacity in
                        bank.opacity(opacity)
                    } keyframes: { _ in
                        MoveKeyframe(1.0)
                        CubicKeyframe(0.0, duration: 1)
                    }
            }
        }
    }
}

private struct HomeSnowBank: ViewModifier {
    let embedded: Bool
    private let snow = HomeSnowSwitch()
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.embeddedHomeShown) private var embeddedHomeShown
    @State private var appeared = false

    func body(content: Content) -> some View {
        let shown = appeared && snow.isOn
        content
            .background {
                ZStack {
                    if shown {
                        SnowBank(dark: colorScheme == .dark)
                            .frame(height: SnowBank.height)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 1), value: shown)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            }
            .onAppear {
                appeared = true
                if embedded { embeddedHomeShown.wrappedValue = true }
            }
            .onDisappear {
                appeared = false
                if embedded { embeddedHomeShown.wrappedValue = false }
            }
    }
}

private struct Snowfall: UIViewRepresentable {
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
private final class SnowfallView: SKView {
    let snow = SnowScene()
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
            Look(scale: 0.08, alpha: dark ? 0.35 : 0.5),
            Look(scale: 0.15, alpha: dark ? 0.6 : 0.7),
            Look(scale: dark ? 0.28 : 0.22, alpha: dark ? 0.9 : 0.8),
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

private struct SnowBank: View {
    let dark: Bool

    static let height: CGFloat = 112

    /// Crest heights in points above the bottom, against `height`.
    private static func crests(_ points: [(x: CGFloat, height: CGFloat)]) -> [CGPoint] {
        points.map { CGPoint(x: $0.x, y: $0.height / height) }
    }

    private static let back = crests([
        (0, 93), (0.05, 99), (0.14, 95), (0.2, 98), (0.34, 104), (0.46, 97), (0.53, 99), (0.67, 108),
        (0.79, 98), (0.9, 103), (1, 96),
    ])
    private static let front = crests([
        (0, 76), (0.06, 88), (0.15, 79), (0.24, 70), (0.37, 84), (0.44, 81), (0.55, 68), (0.7, 87),
        (0.78, 83), (0.88, 72), (0.95, 86), (1, 78),
    ])

    var body: some View {
        let back: [Gradient.Stop] = dark
            ? [.init(color: Color(hex: 0x8EA0C4), location: 0), .init(color: Color(hex: 0x586688), location: 0.25),
               .init(color: Color(hex: 0x262E44), location: 1)]
            : [.init(color: Color(hex: 0xEEF2FA), location: 0), .init(color: Color(hex: 0xD0DBEC), location: 0.35),
               .init(color: Color(hex: 0xC8D4E8), location: 1)]
        let front: [Gradient.Stop] = dark
            ? [.init(color: Color(hex: 0xB8C8E4), location: 0), .init(color: Color(hex: 0x7080A2), location: 0.3),
               .init(color: Color(hex: 0x3A445E), location: 0.65), .init(color: Color(hex: 0x1E2436), location: 1)]
            : [.init(color: .white, location: 0), .init(color: Color(hex: 0xF7F9FD), location: 0.4),
               .init(color: Color(hex: 0xE2E9F5), location: 1)]
        ZStack {
            Drift(crestShares: Self.back)
                .fill(LinearGradient(
                    stops: back, startPoint: UnitPoint(x: 0.5, y: 0.06), endPoint: UnitPoint(x: 0.5, y: dark ? 0.55 : 0.75)
                ))
                .shadow(
                    color: dark ? Color(hex: 0x96AFDC, alpha: 0.28) : Color(hex: 0x788CAF, alpha: 0.25),
                    radius: dark ? 5 : 3, y: -1
                )
            Drift(crestShares: Self.front)
                .fill(LinearGradient(stops: front, startPoint: UnitPoint(x: 0.5, y: 0.2), endPoint: .bottom))
                .shadow(
                    color: dark ? .black.opacity(0.45) : Color(hex: 0x60769C, alpha: 0.22),
                    radius: dark ? 4 : 5, y: dark ? -2 : -3
                )
        }
        // Drawn once into one texture, so its shadows are not blurred again while the snow falls over it.
        .drawingGroup()
    }
}

private struct Drift: Shape {
    let crestShares: [CGPoint]

    func path(in rect: CGRect) -> Path {
        let points = crestShares.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.maxY - $0.y * rect.height) }
        var path = Path()
        guard let first = points.first, let last = points.last else { return path }
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: first)
        for (point, next) in zip(points, points.dropFirst()) {
            path.addQuadCurve(to: CGPoint(x: (point.x + next.x) / 2, y: (point.y + next.y) / 2), control: point)
        }
        path.addQuadCurve(to: last, control: last)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
