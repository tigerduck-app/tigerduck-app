import SwiftUI

/// The small filled circle that marks something unread or waiting.
struct UnreadDot: View {
    var size: CGFloat = 7
    var style = AnyShapeStyle(.tint)

    var body: some View {
        Circle()
            .fill(style)
            .frame(width: size, height: size)
    }
}
