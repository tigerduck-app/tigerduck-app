import SwiftUI

extension View {
    func cardPadding() -> some View {
        self.padding(TigerDuckTheme.Spacing.lg)
    }

    /// For a small card that stands beside others, such as one number with its label.
    func compactCardPadding() -> some View {
        self.padding(TigerDuckTheme.Spacing.md)
    }
}

extension View {
    func centeredListRow() -> some View {
        frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets())
    }
}
