import SwiftUI

struct TintBadge: View {
    enum Size {
        /// In a list row, beside other text.
        case small
        /// On the page of one item, its tags included.
        case large
    }

    static let fillOpacity = 0.12

    private let text: String
    private let tint: AnyShapeStyle
    private let size: Size

    init(text: String, tint: some ShapeStyle, size: Size = .small) {
        self.text = text
        self.tint = AnyShapeStyle(tint)
        self.size = size
    }

    var body: some View {
        Text(text)
            .font(size == .small ? TigerDuckTheme.Typography.caption2 : TigerDuckTheme.Typography.caption)
            .padding(.horizontal, size == .small ? 6 : 8)
            .padding(.vertical, size == .small ? 2 : 3)
            .background(tint.opacity(Self.fillOpacity), in: Capsule())
            .foregroundStyle(tint)
    }
}
