import SwiftUI

/// The mark that takes an item out while a page is edited, for a button's label.
struct RemoveBadge: View {
    /// Smaller where the item under the badge is hardly wider than it, and is dragged itself.
    var touchSide: CGFloat = 44

    var body: some View {
        Image(systemName: "xmark.circle.fill")
            .font(.title3)
            .foregroundStyle(.white, .red)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .contentShape(TouchArea(width: touchSide, height: touchSide))
    }
}
