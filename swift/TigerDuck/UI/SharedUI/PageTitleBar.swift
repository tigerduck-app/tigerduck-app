import SwiftUI

/// A page's title as the first row of its content, scrolling away with it.
struct PageTitleBar<Title: View, Trailing: View>: View {
    var minHeight: CGFloat?
    let title: Title
    let trailing: Trailing

    init(minHeight: CGFloat? = nil, @ViewBuilder title: () -> Title, @ViewBuilder trailing: () -> Trailing) {
        self.minHeight = minHeight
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
        .frame(minHeight: minHeight)
        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
        .padding(.top, TigerDuckTheme.Spacing.md)
    }
}

extension PageTitleBar where Title == Text {
    init(_ title: String, minHeight: CGFloat? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.init(minHeight: minHeight, title: { Text(title) }, trailing: trailing)
    }
}
