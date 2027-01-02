import SwiftUI

extension View {
    func glassCard(cornerRadius: CGFloat = TigerDuckTheme.CornerRadius.lg) -> some View {
        modifier(GlassCardModifier(cornerRadius: cornerRadius))
    }
}

private struct GlassCardModifier: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content.background(
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(GlassCard.surface(colorScheme))
                .glassCardShadow()
        )
    }
}

/// Shared by `glassCard` and `presetCardRow`, so a card split across list rows looks the same as
/// a whole one.
enum GlassCard {
    // The material over the flat light page reads as grey, so light cards are white.
    static func surface(_ colorScheme: ColorScheme) -> AnyShapeStyle {
        colorScheme == .light ? AnyShapeStyle(Color.white) : AnyShapeStyle(.ultraThinMaterial)
    }
}

extension View {
    /// Stays inside the 8 pt gap between list cards: a card's shadow never falls on its neighbour,
    /// which a list may draw above or below it.
    func glassCardShadow() -> some View {
        shadow(color: .black.opacity(0.15), radius: 4, x: 0, y: 2)
    }
}

extension View {
    @ViewBuilder
    func floatingGlass<S: Shape>(in shape: S) -> some View {
        if #available(iOS 26, macOS 26, *) {
            glassEffect(.regular.interactive(), in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .shadow(color: .black.opacity(0.14), radius: 11, y: 6)
        }
    }
}
