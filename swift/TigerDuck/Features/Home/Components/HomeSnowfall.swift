import CoreMotion
import Defaults
import SwiftUI
import UIKit

extension View {
    /// Snow over Home while the portal turns it on (`snow` in `GET /v4/app-home`) and the stored
    /// answer is fresh: falling snow over the content, which Reduce Motion stops, and a bank behind it.
    func homeSnow() -> some View { modifier(HomeSnow()) }
}

private struct HomeSnow: ViewModifier {
    @Default(.appHome) private var home
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var ticker = MinuteTicker(interval: 60)

    func body(content: Content) -> some View {
        let _ = ticker.tick
        let _ = AppClockState.shared.version
        let snowing = home.map { $0.answer.snow && AppHomeCopy.shown.isFresh(storedAt: $0.fetchedAt, now: AppClock.now()) }
            ?? false
        let dark = colorScheme == .dark
        content
            .overlay {
                if snowing, !reduceMotion {
                    Snowfall(dark: dark)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .background {
                if snowing {
                    SnowBank(dark: dark)
                        .frame(height: SnowBank.height)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .ignoresSafeArea()
                        .accessibilityHidden(true)
                }
            }
    }
}

/// Three depths of soft flakes from one `CAEmitterLayer`, which the render server animates, so the
/// app spends no time per flake. The field leans with the wind and turns with the phone, so the snow
/// falls toward the ground as the phone tilts.
private struct Snowfall: UIViewRepresentable {
    let dark: Bool

    func makeUIView(context: Context) -> SnowfallView { SnowfallView() }

    func updateUIView(_ view: SnowfallView, context: Context) { view.dark = dark }
}

private final class SnowfallView: UIView {
    var dark = true {
        didSet { if dark != oldValue { configure() } }
    }

    private var emitter: CAEmitterLayer?
    private var configuredSize = CGSize.zero
    private var ticker: CADisplayLink?
    private var resizedAt: CFTimeInterval?
    private var lean: CGFloat = SnowfallView.wind
    private var watchesMotion = false {
        didSet { if watchesMotion != oldValue { Self.watchMotion(watchesMotion) } }
    }

    /// Shared by every snowfall view; read by polling, at most 30 times a second.
    private static let motion = CMMotionManager()
    private static var motionWatchers = 0
    /// The fall's lean from straight down with the phone upright, in radians toward the right.
    private static let wind: CGFloat = 0.14
    private static let steepest: CGFloat = 0.38
    private static let mostPhoneWidths: CGFloat = 2.2

    private struct Depth {
        let name: String
        let birthRate: Float
        let pointsPerSecond: CGFloat
        let scale: CGFloat
        let alpha: Float
    }

    /// Over a light page the flakes are fainter and the nearest smaller, since they cross dark text.
    private static func depths(dark: Bool) -> [Depth] {
        [
            Depth(name: "far", birthRate: 12, pointsPerSecond: 26, scale: 0.08, alpha: dark ? 0.35 : 0.5),
            Depth(name: "middle", birthRate: 8, pointsPerSecond: 44, scale: 0.15, alpha: dark ? 0.6 : 0.7),
            Depth(name: "near", birthRate: 2.5, pointsPerSecond: 78, scale: dark ? 0.28 : 0.22, alpha: dark ? 0.9 : 0.8),
        ]
    }

    private static func flake(_ stops: [(gray: CGColor, at: CGFloat)]) -> CGImage? {
        let side = 48
        let space = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let gradient = CGGradient(
            colorsSpace: space, colors: stops.map(\.gray) as CFArray, locations: stops.map(\.at)
        ) else { return nil }
        let center = CGPoint(x: side / 2, y: side / 2)
        context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center,
                                   endRadius: CGFloat(side) / 2, options: [])
        return context.makeImage()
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

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != configuredSize else { return }
        guard let emitter else { return configure() }
        // A live resize lays out many sizes in a row; `turn` rebuilds once it settles.
        emitter.position = CGPoint(x: bounds.midX, y: bounds.midY)
        resizedAt = CACurrentMediaTime()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        if window == nil {
            ticker?.invalidate()
            ticker = nil
            watchesMotion = false
        } else {
            if ticker == nil {
                let ticker = CADisplayLink(target: self, selector: #selector(turn))
                ticker.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30)
                ticker.add(to: .main, forMode: .common)
                self.ticker = ticker
            }
            watchesMotion = true
            let scene = window?.windowScene
            NotificationCenter.default.addObserver(
                self, selector: #selector(sceneActivated), name: UIScene.didActivateNotification, object: scene
            )
            NotificationCenter.default.addObserver(
                self, selector: #selector(sceneDeactivated), name: UIScene.willDeactivateNotification, object: scene
            )
        }
    }

    /// Motion runs while any snowfall view is in an active window, so one leaving does not stop another's.
    private static func watchMotion(_ watching: Bool) {
        motionWatchers += watching ? 1 : -1
        if watching, motionWatchers == 1, motion.isDeviceMotionAvailable {
            motion.deviceMotionUpdateInterval = 1.0 / 30
            motion.startDeviceMotionUpdates()
        } else if !watching, motionWatchers == 0 {
            motion.stopDeviceMotionUpdates()
        }
    }

    /// An emitter can come back from the background empty, so a return starts a fresh, already full fall.
    @objc private func sceneActivated() {
        ticker?.isPaused = false
        watchesMotion = window != nil
        configure()
    }

    @objc private func sceneDeactivated() {
        ticker?.isPaused = true
        watchesMotion = false
    }

    @objc private func turn() {
        if let resizedAt, CACurrentMediaTime() - resizedAt > 0.3 { configure() }
        let gust = 0.05 * sin(CACurrentMediaTime() * 2 * .pi / 9)
        let target = min(max(Self.wind + gust + tilt() * 0.6, -Self.steepest), Self.steepest)
        lean += (target - lean) * 0.08
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        emitter?.setAffineTransform(CGAffineTransform(rotationAngle: -lean))
        CATransaction.commit()
    }

    /// The ground's direction from the screen's down, in radians toward the right; near zero lying flat.
    private func tilt() -> CGFloat {
        guard let gravity = Self.motion.deviceMotion?.gravity else { return 0 }
        let (right, down): (Double, Double) = switch window?.windowScene?.effectiveGeometry.interfaceOrientation {
        case .portraitUpsideDown: (-gravity.x, gravity.y)
        case .landscapeLeft: (gravity.y, gravity.x)
        case .landscapeRight: (-gravity.y, -gravity.x)
        default: (gravity.x, -gravity.y)
        }
        return CGFloat(atan2(right, abs(down) + 0.35))
    }

    private func configure() {
        let size = bounds.size
        guard size.width > 0, size.height > 0 else { return }
        configuredSize = size
        resizedAt = nil
        let field = CGSize(
            width: size.width * cos(Self.steepest) + size.height * sin(Self.steepest),
            height: size.width * sin(Self.steepest) + size.height * cos(Self.steepest)
        )
        let emitter = CAEmitterLayer()
        emitter.bounds = CGRect(origin: .zero, size: field)
        emitter.position = CGPoint(x: size.width / 2, y: size.height / 2)
        emitter.setAffineTransform(CGAffineTransform(rotationAngle: -lean))
        emitter.emitterShape = .line
        emitter.emitterPosition = CGPoint(x: field.width / 2, y: -16)
        emitter.emitterSize = CGSize(width: field.width * 1.1, height: 1)
        let thinning: Float = ProcessInfo.processInfo.isLowPowerModeEnabled ? 0.5 : 1
        let widthShare = Float(min(field.width / 393, Self.mostPhoneWidths))
        let image = dark ? Self.darkFlake : Self.lightFlake
        var longest: Float = 0
        emitter.emitterCells = Self.depths(dark: dark).map { depth in
            let cell = CAEmitterCell()
            cell.name = depth.name
            cell.contents = image
            cell.color = UIColor(white: 1, alpha: CGFloat(depth.alpha)).cgColor
            cell.alphaRange = 0.2
            cell.birthRate = depth.birthRate * widthShare * thinning
            cell.velocity = depth.pointsPerSecond
            cell.velocityRange = depth.pointsPerSecond * 0.35
            cell.lifetime = Float((field.height + 48) / (depth.pointsPerSecond * 0.65))
            // An emitter cell's longitude of pi points down the layer.
            cell.emissionLongitude = .pi
            cell.emissionRange = .pi / 9
            cell.scale = depth.scale
            cell.scaleRange = depth.scale * 0.8
            longest = max(longest, cell.lifetime)
            return cell
        }
        // Set before the layer joins the tree, so the render server starts it a full fall earlier
        // and the screen is already snowing when Home appears.
        emitter.beginTime = CACurrentMediaTime() - CFTimeInterval(longest)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.emitter?.removeFromSuperlayer()
        layer.addSublayer(emitter)
        CATransaction.commit()
        self.emitter = emitter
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
        // Lit at the crest and shaded below it, as snow under light from above.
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
