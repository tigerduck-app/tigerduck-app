#if os(iOS)
import SwiftUI

extension View {
    /// The page's title at the leading end of the navigation bar, in the size of the titles other
    /// pages draw above their content. The bar keeps the title for the back button and the search.
    func pageHeading(_ title: String) -> some View {
        pageHeading(title) { Text(title) }
    }

    func pageHeading(_ title: String, @ViewBuilder heading: () -> some View) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(removing: .title)
            .toolbar { PageHeadingToolbarItem(heading: heading()) }
    }
}

private struct PageHeadingToolbarItem<Heading: View>: ToolbarContent {
    let heading: Heading

    var body: some ToolbarContent {
        if #available(iOS 26, *) {
            ToolbarItem(placement: .topBarLeading) { PageHeadingText(heading: heading) }
                .sharedBackgroundVisibility(.hidden)
        } else {
            // iOS 18 keeps the removed bar title as a label with clear text that VoiceOver still reads.
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 0, height: 0).accessibilityHidden(true) }
            ToolbarItem(placement: .topBarLeading) { PageHeadingText(heading: heading) }
        }
    }
}

/// The bar offers a leading item less width than its text needs and leaves out one wider than the
/// room it has, so the heading takes a set width, room for a back button and two trailing items on
/// a 375 pt phone, and a longer title shrinks into it.
private struct PageHeadingText<Heading: View>: View {
    let heading: Heading
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        heading
            .font(TigerDuckTheme.Typography.title)
            .foregroundStyle(Color.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: sizeClass == .regular ? 360 : 180, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}
#endif
