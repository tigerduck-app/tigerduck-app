import Defaults
import SwiftUI

extension View {
    /// Snow falling over the app while Home shows and the portal turns snow on (`snow` in
    /// `GET /v4/app-home`, while the stored answer is fresh). It starts at the top; once Home is
    /// left or snow turns off, no new flake starts and the rest fall out of sight. Reduce Motion
    /// shows none.
    /// Home opened from More counts as Home while More is the selected tab, until More's stack shows
    /// another of its own pages at the top.
    func snowfall(onHome: Bool, onMore: Bool) -> some View {
        modifier(SnowfallOverlay(onHome: onHome, onMore: onMore))
    }

    /// The snow bank along Home's bottom, behind its content and the tab bar, fading in and out.
    func homeSnowBank() -> some View { modifier(HomeSnowBank()) }

    /// A page of More's own stack, Home or another, for `snowfall(onHome:onMore:)`.
    func moreSnowPage(isHome: Bool) -> some View { modifier(MoreSnowPage(isHome: isHome)) }

    /// On a page other than Home, Home's snow bank fading out after the app leaves Home.
    func homeSnowBankFading(_ fades: Bool) -> some View { modifier(HomeSnowBankFading(fades: fades)) }
}

extension EnvironmentValues {
    @Entry fileprivate var homeSnowBankFade = HomeSnowBankFade()
    @Entry fileprivate var homeInMore: Binding<Bool> = .constant(false)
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
    let onMore: Bool
    private let snow = HomeSnowSwitch()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var falling = false
    @State private var timesLeftHome = 0
    @State private var homeInMore = false

    func body(content: Content) -> some View {
        let home = onHome || (onMore && homeInMore)
        let emitting = home && snow.isOn && !reduceMotion
        content
            .environment(\.homeSnowBankFade, HomeSnowBankFade(snowing: snow.isOn, timesLeftHome: timesLeftHome))
            .environment(\.homeInMore, $homeInMore)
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

private struct MoreSnowPage: ViewModifier {
    let isHome: Bool
    @Environment(\.homeInMore) private var homeInMore

    func body(content: Content) -> some View {
        content.onAppear { homeInMore.wrappedValue = isHome }
    }
}

private struct HomeSnowBank: ViewModifier {
    private let snow = HomeSnowSwitch()
    @Environment(\.colorScheme) private var colorScheme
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
            .onAppear { appeared = true }
            .onDisappear { appeared = false }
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
