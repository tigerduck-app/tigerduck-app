import SwiftUI
import UIKit

struct FeatureCardView: View {
    let feature: AppFeature
    var showsDot = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    @State private var nameWidth: CGFloat = 0
    @ScaledMetric(relativeTo: .title2) private var dotSize: CGFloat = 12

    var body: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.sm) {
            HStack {
                Image(systemName: feature.iconName)
                    .font(.title2)
                    .foregroundStyle(.tint)
                    .frame(width: 28, height: 28)
                Spacer()
            }
            Text(Self.hyphenated(feature.displayName, width: nameWidth, font: nameFont, locale: locale))
                .font(TigerDuckTheme.Typography.headline)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self, of: \.size.width) { nameWidth = $0 }
        }
        // Every card in a row is as tall as its longest name.
        .frame(maxHeight: .infinity, alignment: .top)
        .cardPadding()
        .presetCard()
        .overlay(alignment: .topTrailing) {
            if showsDot {
                UnreadDot(size: dotSize, style: AnyShapeStyle(Color.badgeRed))
                    .offset(x: dotSize / 2 - Self.cornerArcInset, y: Self.cornerArcInset - dotSize / 2)
            }
        }
    }

    /// How far the middle of the card's rounded corner sits in from each edge, where the dot is
    /// centered so it straddles the edge like a notification badge.
    private static let cornerArcInset = TigerDuckTheme.CornerRadius.lg * (1 - 1 / 2.squareRoot())

    private var nameFont: UIFont {
        UIFont.preferredFont(
            forTextStyle: .headline,
            compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        )
    }

    /// `name` with soft hyphens, at the points `locale` allows, in each word wider than `width`.
    /// A word that fits is left whole, so it moves to the next line instead of being hyphenated.
    static func hyphenated(_ name: String, width: CGFloat, font: UIFont, locale: Locale) -> String {
        guard width > 0, CFStringIsHyphenationAvailableForLocale(locale as CFLocale) else { return name }
        return name.split(separator: " ", omittingEmptySubsequences: false).map { word in
            let word = String(word)
            guard (word as NSString).size(withAttributes: [.font: font]).width > width else { return word }
            let hyphenated = NSMutableString(string: word)
            let whole = CFRange(location: 0, length: hyphenated.length)
            var index = whole.length
            // From the end, so each insertion leaves the earlier locations where they were.
            while index > 0 {
                let location = CFStringGetHyphenationLocationBeforeIndex(
                    word as CFString, index, whole, 0, locale as CFLocale, nil
                )
                guard location != kCFNotFound, location > 0 else { break }
                hyphenated.insert("\u{00AD}", at: location)
                index = location
            }
            return hyphenated as String
        }.joined(separator: " ")
    }
}
