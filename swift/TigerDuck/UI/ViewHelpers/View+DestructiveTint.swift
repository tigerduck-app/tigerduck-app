import SwiftUI

extension View {
    /// A list or a menu draws a destructive button's title red but its icon in the accent color.
    @ViewBuilder
    func destructiveTint(_ isDestructive: Bool = true) -> some View {
        if isDestructive { tint(.red) } else { self }
    }
}
