import SwiftUI

/// A `LazyVGrid` drops a cell scrolled off the screen, and with it the gesture of the finger on it.
struct TwoColumns: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        let heights = rowHeights(subviews, width: width)
        return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(max(heights.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let cell = ProposedViewSize(width: cellWidth(bounds.width), height: nil)
        var y = bounds.minY
        for (row, height) in rowHeights(subviews, width: bounds.width).enumerated() {
            for column in 0..<2 where row * 2 + column < subviews.count {
                let x = bounds.minX + CGFloat(column) * (cellWidth(bounds.width) + spacing)
                subviews[row * 2 + column].place(at: CGPoint(x: x, y: y), proposal: cell)
            }
            y += height + spacing
        }
    }

    static func cellWidth(_ width: CGFloat, spacing: CGFloat) -> CGFloat { max((width - spacing) / 2, 0) }

    private func cellWidth(_ width: CGFloat) -> CGFloat { Self.cellWidth(width, spacing: spacing) }

    private func rowHeights(_ subviews: Subviews, width: CGFloat) -> [CGFloat] {
        let cell = ProposedViewSize(width: cellWidth(width), height: nil)
        return stride(from: 0, to: subviews.count, by: 2).map { first in
            subviews[first..<min(first + 2, subviews.count)].map { $0.sizeThatFits(cell).height }.max() ?? 0
        }
    }
}
