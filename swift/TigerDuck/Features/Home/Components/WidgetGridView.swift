import SwiftUI

struct WidgetGridView: View {
    @Binding var widgets: [WidgetItem]
    let isEditing: Bool
    var onRemove: ((WidgetItem) -> Void)? = nil
    var onTap: ((AppFeature) -> Void)? = nil
    var onAdd: (() -> Void)? = nil
    var onReorder: (() -> Void)? = nil

    @State private var drag = ReorderDrag(.grid)

    var body: some View {
        TwoColumns(spacing: TigerDuckTheme.Spacing.md) {
            ForEach(widgets) { widget in
                widgetCell(widget)
            }
        }
        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
        .reorderArea(drag, ids: widgetIDs())
    }

    @ViewBuilder
    private func widgetCell(_ widget: WidgetItem) -> some View {
        if isEditing {
            cardContent(widget)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(widget.feature.displayName)
                .reorderAccessibilityActions(
                    widget.id,
                    shown: widgetIDs(),
                    currentIDs: widgetIDs,
                    moveAction: moveWidgets,
                    onPersist: { onReorder?() }
                )
                .reorderHandle(widget.id, among: widgetIDs(), in: drag) { id, target in
                    ReorderMove.move(id, onto: target, in: widgetIDs(), moveAction: moveWidgets)
                    onReorder?()
                }
                .overlay(alignment: .topLeading) {
                    Button { onRemove?(widget) } label: {
                        RemoveBadge()
                    }
                    .accessibilityLabel(String(localized: "action_remove"))
                    .accessibilityValue(widget.feature.displayName)
                    .offset(x: -6, y: -6)
                    .opacity(drag.heldID == widget.id ? 0 : 1)
                }
                .reorderItem(widget.id, in: drag, plate: ReorderPlate(
                    shape: AnyShape(RoundedRectangle(cornerRadius: TigerDuckTheme.CornerRadius.lg, style: .continuous)),
                    color: .secondarySystemGroupedBackgroundCompat
                ))
        } else {
            // A real `Button` wins the first press against the enclosing scroll view on
            // iOS 18. See View+ScrollSafeGesture.
            cardContent(widget)
                .scrollSafeTapAction { onTap?(widget.feature) }
        }
    }

    private func cardContent(_ widget: WidgetItem) -> some View {
        WidgetContainer(feature: widget.feature, size: widget.size) {
            SimpleWidgetContent(feature: widget.feature, size: widget.size)
        }
    }

    private func widgetIDs() -> [String] {
        widgets.map(\.id)
    }

    private func moveWidgets(_ offsets: IndexSet, to destination: Int) {
        widgets.move(fromOffsets: offsets, toOffset: destination)
    }
}

/// A `LazyVGrid` drops a cell scrolled off the screen, and with it the gesture of the finger on it.
private struct TwoColumns: Layout {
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

    private func cellWidth(_ width: CGFloat) -> CGFloat { max((width - spacing) / 2, 0) }

    private func rowHeights(_ subviews: Subviews, width: CGFloat) -> [CGFloat] {
        let cell = ProposedViewSize(width: cellWidth(width), height: nil)
        return stride(from: 0, to: subviews.count, by: 2).map { first in
            subviews[first..<min(first + 2, subviews.count)].map { $0.sizeThatFits(cell).height }.max() ?? 0
        }
    }
}
