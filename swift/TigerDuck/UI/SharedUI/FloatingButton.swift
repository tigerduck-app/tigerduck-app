import SwiftUI

/// The surface of a button that floats over a page, in the theme colour.
private struct FloatingButtonSurface<Outline: Shape>: ViewModifier {
    let outline: Outline
    @Environment(AppEnvironment.self) private var app: AppEnvironment?

    func body(content: Content) -> some View {
        let glyph = content.foregroundStyle(.white).contentShape(outline)
        if #available(iOS 26, macOS 26, *) {
            glyph.glassEffect(.regular.tint(app?.preferences.accentColor ?? .accentColor).interactive(), in: outline)
        } else {
            glyph
                .background(.tint, in: outline)
                .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
        }
    }
}

struct FloatingCircleButton: View {
    static let size: CGFloat = 56

    let title: String
    let systemImage: String
    /// Moves a glyph whose drawing sits off the centre of its box.
    var glyphLift: CGFloat = 0
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title2)
                .offset(y: -glyphLift)
                .frame(width: Self.size, height: Self.size)
                .modifier(FloatingButtonSurface(outline: .circle))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: systemImage) }
    }
}

struct FloatingCapsuleButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.callout.bold())
                .padding(.horizontal, TigerDuckTheme.Spacing.lg)
                .padding(.vertical, TigerDuckTheme.Spacing.md)
                .modifier(FloatingButtonSurface(outline: .capsule))
        }
        .buttonStyle(.plain)
    }
}
