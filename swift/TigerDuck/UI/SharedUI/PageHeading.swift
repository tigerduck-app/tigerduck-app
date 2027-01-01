#if os(iOS)
import SwiftUI

extension View {
    /// The page's title at the leading end of the navigation bar, in the size of the titles other
    /// pages draw above their content. The bar keeps the title for the back button and the search.
    func pageHeading(_ title: String) -> some View {
        modifier(PlainPageHeading(title: title))
    }

    func pageHeading(_ title: String, phoneWidth: CGFloat, @ViewBuilder heading: () -> some View) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(removing: .title)
            .toolbar { PageHeadingToolbarItem(heading: heading(), phoneWidth: phoneWidth) }
    }
}

/// Leaves room for a back button and two trailing items, also on a phone 320 pt wide.
private struct PlainPageHeading: ViewModifier {
    let title: String
    @State private var headingWidth: CGFloat = 180

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { min(180, max($0.size.width, 320) - 195) } action: { headingWidth = $0 }
            .pageHeading(title, phoneWidth: headingWidth) { Text(title) }
    }
}

private struct PageHeadingToolbarItem<Heading: View>: ToolbarContent {
    let heading: Heading
    let phoneWidth: CGFloat

    var body: some ToolbarContent {
        if #available(iOS 26, *) {
            ToolbarItem(placement: .topBarLeading) { PageHeadingText(heading: heading, phoneWidth: phoneWidth) }
                .sharedBackgroundVisibility(.hidden)
        } else {
            // iOS 18 keeps the removed bar title as a label with clear text that VoiceOver still reads.
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 0, height: 0).accessibilityHidden(true) }
            ToolbarItem(placement: .topBarLeading) { PageHeadingText(heading: heading, phoneWidth: phoneWidth) }
        }
    }
}

/// The bar offers a leading item less width than its text needs and leaves out one wider than the
/// room it has, so the heading takes a set width, and one too long for it two smaller lines.
private struct PageHeadingText<Heading: View>: View {
    let heading: Heading
    let phoneWidth: CGFloat
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        ViewThatFits(in: .horizontal) {
            heading.font(TigerDuckTheme.Typography.title).lineLimit(1)
            heading.font(TigerDuckTheme.Typography.headline).lineLimit(2).minimumScaleFactor(0.6)
        }
        .foregroundStyle(Color.textPrimary)
        .frame(width: sizeClass == .regular ? 360 : phoneWidth, alignment: .leading)
        .accessibilityAddTraits(.isHeader)
    }
}
#endif
