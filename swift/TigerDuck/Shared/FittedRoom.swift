import SwiftUI

/// A room as large as its line allows, with the change mark in front. A name too long for the
/// smallest size takes two lines.
struct FittedRoom: View {
    let room: String
    let isChanged: Bool
    let font: Font

    var body: some View {
        ViewThatFits(in: .horizontal) {
            line(font)
            line(.title2)
            line(.title3)
            line(.headline)
            line(.headline, limit: 2)
        }
        .minimumScaleFactor(0.4)
    }

    private func line(_ font: Font, limit: Int = 1) -> some View {
        HStack(spacing: 4) {
            if isChanged {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.callout.bold())
                    .accessibilityHidden(true)
            }
            Text(room)
                .font(font.bold())
        }
        .lineLimit(limit)
    }
}
