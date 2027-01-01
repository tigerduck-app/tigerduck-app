#if os(macOS)
import SwiftUI

enum MacContentWidth {
    static let narrow: CGFloat = 720
    static let standard: CGFloat = 980
    static let wide: CGFloat = 1280
}

extension View {
    func macReadableContent(
        maxWidth: CGFloat = MacContentWidth.standard,
        horizontalPadding: CGFloat = 28,
        verticalPadding: CGFloat = 28
    ) -> some View {
        self
            .frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
    }

    func macCard(_ fill: some ShapeStyle, cornerRadius: CGFloat = TigerDuckTheme.CornerRadius.lg) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return background(shape.fill(fill)).overlay(shape.stroke(Color.primary.opacity(0.06), lineWidth: 0.5))
    }
}
#endif
