import SwiftUI

/// A short label in a capsule of its own tint.
struct TintBadge: View {
    static let fillOpacity = 0.12

    let text: String
    let tint: Color
    var font: Font = TigerDuckTheme.Typography.caption2
    var padding = EdgeInsets(top: 2, leading: 6, bottom: 2, trailing: 6)

    var body: some View {
        Text(text)
            .font(font)
            .padding(padding)
            .background(tint.opacity(Self.fillOpacity), in: Capsule())
            .foregroundStyle(tint)
    }
}
