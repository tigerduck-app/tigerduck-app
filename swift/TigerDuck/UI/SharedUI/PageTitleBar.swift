import SwiftUI

/// A page's title as the first row of its content, scrolling away with it.
struct PageTitleBar<Title: View, Trailing: View>: View {
    let title: Title
    let trailing: Trailing

    init(@ViewBuilder title: () -> Title, @ViewBuilder trailing: () -> Trailing) {
        self.title = title()
        self.trailing = trailing()
    }

    var body: some View {
        HStack {
            title
                .font(TigerDuckTheme.Typography.title)
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            trailing
        }
        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
        .padding(.top, TigerDuckTheme.Spacing.md)
    }
}
