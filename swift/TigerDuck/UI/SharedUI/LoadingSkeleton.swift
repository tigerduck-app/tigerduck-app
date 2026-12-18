import SwiftUI

struct LoadingSkeleton: View {
    enum Layout {
        case cards(count: Int = 6)
        case rows(count: Int = 8, leading: Bool = false)
        case paragraphs
    }

    let layout: Layout
    let policy: VisualStylePolicy
    /// The space on either side, which a list row with no insets leaves to its content.
    var inset: CGFloat = TigerDuckTheme.Spacing.lg

    static var paragraphs: LoadingSkeleton { LoadingSkeleton(layout: .paragraphs, policy: VisualStylePolicy(preset: .default)) }

    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 28

    private static let fractions: [CGFloat] = [0.78, 0.6, 0.7, 0.52, 0.74, 0.64, 0.56, 0.68]

    var body: some View {
        Group {
            switch layout {
            case .cards(let count): cards(count)
            case .rows(let count, let leading): rows(count, leading: leading)
            case .paragraphs: paragraphs
            }
        }
        .accessibilityRepresentation { ProgressView() }
        .armsLoadingReveal()
    }

    private func cards(_ count: Int) -> some View {
        VStack(spacing: TigerDuckTheme.Spacing.sm) {
            ForEach(0..<count, id: \.self) { index in
                VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.xs) {
                    HStack(spacing: TigerDuckTheme.Spacing.md) {
                        SkeletonLine(fraction: Self.fraction(index), font: .headline)
                        SkeletonLine(width: 36, font: .caption)
                    }
                    SkeletonLine(fraction: 1, font: .subheadline)
                    SkeletonLine(fraction: Self.fraction(index + 3) * 0.9, font: .subheadline)
                }
                .skeletonShimmer()
                .padding(TigerDuckTheme.Spacing.lg)
                .presetCard(policy: policy)
            }
        }
        .padding(.horizontal, inset)
        .padding(.vertical, TigerDuckTheme.Spacing.xs)
    }

    private func rows(_ count: Int, leading: Bool) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { index in
                if index > 0 {
                    Divider().padding(.leading, TigerDuckTheme.Spacing.lg + (leading ? iconSize + TigerDuckTheme.Spacing.md : 0))
                }
                HStack(spacing: TigerDuckTheme.Spacing.md) {
                    if leading {
                        RoundedRectangle(cornerRadius: TigerDuckTheme.CornerRadius.sm)
                            .fill(SkeletonLine.fill)
                            .frame(width: iconSize, height: iconSize)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: TigerDuckTheme.Spacing.md) {
                            SkeletonLine(fraction: Self.fraction(index), font: .body)
                            SkeletonLine(width: 40, font: .caption)
                        }
                        SkeletonLine(fraction: Self.fraction(index + 5) * 0.8, font: .subheadline)
                    }
                }
                .skeletonShimmer()
                .padding(.horizontal, TigerDuckTheme.Spacing.lg)
                .padding(.vertical, TigerDuckTheme.Spacing.md)
            }
        }
        .presetCard(policy: policy)
        .padding(.horizontal, inset)
        .padding(.vertical, TigerDuckTheme.Spacing.sm)
    }

    private var paragraphs: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.lg) {
            ForEach(0..<3, id: \.self) { paragraph in
                VStack(alignment: .leading, spacing: 0) {
                    SkeletonLine(fraction: 1, font: .body)
                    SkeletonLine(fraction: 1, font: .body)
                    SkeletonLine(fraction: Self.fraction(paragraph + 2), font: .body)
                }
            }
        }
        .skeletonShimmer()
        .padding(.vertical, TigerDuckTheme.Spacing.sm)
    }

    private static func fraction(_ index: Int) -> CGFloat { fractions[index % fractions.count] }
}

private struct SkeletonLine: View {
    static let fill = Color.textPrimary.opacity(0.16)

    var fraction: CGFloat = 1
    var width: CGFloat?
    let font: Font.TextStyle

    @ScaledMetric private var lineHeight: CGFloat

    init(fraction: CGFloat = 1, width: CGFloat? = nil, font: Font.TextStyle) {
        self.fraction = fraction
        self.width = width
        self.font = font
        _lineHeight = ScaledMetric(wrappedValue: Self.height(of: font), relativeTo: font)
    }

    var body: some View {
        Color.clear
            .frame(maxWidth: width ?? .infinity)
            .frame(width: width, height: lineHeight)
            .overlay(alignment: .leading) {
                GeometryReader { geometry in
                    Capsule()
                        .fill(Self.fill)
                        .frame(width: geometry.size.width * fraction, height: lineHeight * 0.5)
                        .frame(maxHeight: .infinity)
                }
            }
    }

    /// The line heights of the text styles at the default size.
    private static func height(of font: Font.TextStyle) -> CGFloat {
        switch font {
        case .headline, .body: 22
        case .subheadline: 20
        case .caption: 16
        default: 22
        }
    }
}

extension View {
    func skeletonShimmer() -> some View {
        modifier(SkeletonShimmer())
    }

    /// Needs `loadingReveal()` on the page. In a List row, apply it to the content the row's `listRow`
    /// modifiers wrap: around them, it hides them from the List.
    func revealsAfterLoading() -> some View {
        modifier(RevealsAfterLoading())
    }

    /// The scope in which rows fade in after a skeleton goes away. A page's views may each set
    /// one; the outermost serves them all, so a skeleton and the rows that follow it in another
    /// branch share it.
    func loadingReveal() -> some View {
        modifier(LoadingRevealScope())
    }

    func armsLoadingReveal() -> some View {
        modifier(ArmsLoadingReveal())
    }
}

private struct SkeletonShimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var swept = false

    func body(content: Content) -> some View {
        content.mask {
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.55), location: 0.35),
                    .init(color: .black, location: 0.5),
                    .init(color: .black.opacity(0.55), location: 0.65),
                ],
                startPoint: UnitPoint(x: swept ? 1 : -1, y: 0.5),
                endPoint: UnitPoint(x: swept ? 2 : 0, y: 0.5)
            )
            .animation(reduceMotion ? nil : .linear(duration: 1.5).repeatForever(autoreverses: false), value: swept)
        }
        .onAppear { swept = !reduceMotion }
        .onChange(of: reduceMotion) { _, reduce in swept = !reduce }
    }
}

/// Lets rows fade in after a skeleton, for a short while once the skeleton has gone or the first
/// row has appeared, whichever comes first.
@MainActor
final class LoadingRevealClock {
    private(set) var isArmed = false
    /// The skeleton's top, so the row that takes its place fades in at once.
    var origin: CGFloat = 0
    private var window: Task<Void, Never>?
    private let wait: @Sendable () async -> Void

    init(wait: @escaping @Sendable () async -> Void = { try? await AppClock.sleep(until: .now + .milliseconds(400)) }) {
        self.wait = wait
    }

    func arm() {
        window?.cancel()
        window = nil
        isArmed = true
    }

    func endSoon() {
        if isArmed, window == nil { openWindow() }
    }

    /// A List calls `onAppear` for its bottom rows first, so a row waits by its position instead.
    func delay(forTop top: CGFloat) -> Double {
        Double(min(max(top - origin, 0) / 50, 12)) * 0.025
    }

    private func openWindow() {
        window = Task { [weak self, wait] in
            await wait()
            guard !Task.isCancelled else { return }
            self?.isArmed = false
        }
    }
}

extension EnvironmentValues {
    @Entry var loadingRevealClock: LoadingRevealClock?
}

private struct LoadingRevealScope: ViewModifier {
    @Environment(\.loadingRevealClock) private var outer
    @State private var clock = LoadingRevealClock()

    func body(content: Content) -> some View {
        content.environment(\.loadingRevealClock, outer ?? clock)
    }
}

private struct ArmsLoadingReveal: ViewModifier {
    @Environment(\.loadingRevealClock) private var clock

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { clock?.origin = $0 }
            .onAppear { clock?.arm() }
            .onDisappear { clock?.endSoon() }
    }
}

private struct RevealsAfterLoading: ViewModifier {
    @Environment(\.loadingRevealClock) private var clock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Bool?
    @State private var top: CGFloat?

    func body(content: Content) -> some View {
        let isShown = shown ?? !(clock?.isArmed ?? false)
        let delay = clock.map { $0.delay(forTop: top ?? $0.origin) } ?? 0
        content
            .animation(reduceMotion ? nil : .easeOut(duration: 0.26).delay(delay)) {
                $0.opacity(isShown ? 1 : 0).blur(radius: isShown || reduceMotion ? 0 : 4)
            }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: {
                if shown == nil { top = $0 }
            }
            .onAppear {
                guard shown == nil else { return }
                clock?.endSoon()
                shown = true
            }
    }
}
