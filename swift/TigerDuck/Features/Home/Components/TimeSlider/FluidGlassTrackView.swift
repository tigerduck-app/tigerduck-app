import SwiftUI
import TigerDuckCore

struct FluidGlassTrackView: View {
    var viewModel: TimeSliderViewModel
    var invertDirection: Bool = false
    var policy: VisualStylePolicy = VisualStylePolicy(preset: .default)
    @State private var lastDragX: CGFloat = 0

    private let trackHeight = TimeSliderMetrics.fluidTrackHeight

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let centerX = width / 2

            ZStack {
                if #available(iOS 26, *) {
                    Capsule()
                        .fill(.clear)
                        .glassEffect(.regular, in: .capsule)
                } else {
                    Capsule()
                        .fill(.ultraThinMaterial)
                }

                tickMarks(centerX: centerX, visibleWidth: width)

                ForEach(viewModel.items) { slot in
                    let startOffset = viewModel.xOffset(for: slot.start)
                    let endOffset = viewModel.xOffset(for: slot.end)
                    let segWidth = max(TimeSliderMetrics.minimumFluidBlockWidth, endOffset - startOffset)
                    let segCenterX = centerX + (startOffset + endOffset) / 2

                    if segCenterX + segWidth / 2 > -50 && segCenterX - segWidth / 2 < width + 50 {
                        let isActive = slot.isOn(at: viewModel.selectedTime)
                        let segOpacity = isActive
                            ? policy.timeSliderActiveSegmentOpacity
                            : policy.timeSliderInactiveSegmentOpacity
                        let lane = viewModel.slotLanes[slot.id] ?? TimeSliderLane(lane: 0, count: 1)
                        let laneHeight = TimeSliderMetrics.fluidSegmentHeight / CGFloat(lane.count)
                        let laneTop = (trackHeight - TimeSliderMetrics.fluidSegmentHeight) / 2 + CGFloat(lane.lane) * laneHeight
                        let top: CGFloat = lane.lane == 0 ? 4 : 0
                        let bottom: CGFloat = lane.lane == lane.count - 1 ? 4 : 0

                        let segment = UnevenRoundedRectangle(
                            topLeadingRadius: top,
                            bottomLeadingRadius: bottom,
                            bottomTrailingRadius: bottom,
                            topTrailingRadius: top
                        )
                        segment
                            .fill(slot.color.opacity(slot.isCancelled ? 0.06 : segOpacity))
                            .overlay {
                                if slot.isCancelled {
                                    segment.strokeBorder(
                                        slot.color.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 2])
                                    )
                                }
                            }
                            .frame(width: segWidth, height: laneHeight)
                            .position(x: segCenterX, y: laneTop + laneHeight / 2)
                            .animation(.smooth(duration: 0.2), value: isActive)
                    }
                }

                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.textPrimary.opacity(0.7))
                    .frame(width: TimeSliderMetrics.selectionThumbWidth, height: TimeSliderMetrics.selectionThumbHeight)
                    .position(x: centerX, y: trackHeight / 2)

                Circle()
                    .fill(thumbGlowColor)
                    .frame(width: TimeSliderMetrics.glowDotSize, height: TimeSliderMetrics.glowDotSize)
                    .shadow(color: thumbGlowColor.opacity(0.6), radius: 6)
                    .position(x: centerX, y: trackHeight / 2)
            }
            .frame(height: trackHeight)
            .clipShape(Capsule())
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let dx = value.translation.width - lastDragX
                        lastDragX = value.translation.width
                        viewModel.onDragChanged(dx: dx, translation: value.translation.width, invertDirection: invertDirection)
                    }
                    .onEnded { _ in
                        lastDragX = 0
                    }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { viewModel.returnToNow() })
        }
        .frame(height: trackHeight)
    }

    private func tickMarks(centerX: CGFloat, visibleWidth: CGFloat) -> some View {
        let selected = viewModel.layout.x(for: viewModel.selectedTime)
        let visible = selected - centerX - 10...selected + visibleWidth - centerX + 10
        let marks = viewModel.layout.marks.filter { visible.contains($0.x) }

        return Canvas { context, _ in
            for mark in marks {
                let size = mark.isLong
                    ? CGSize(width: 1, height: TimeSliderMetrics.majorMarkerHeight)
                    : CGSize(width: TimeSliderMetrics.markerDotSize, height: TimeSliderMetrics.markerDotSize)
                let rect = CGRect(
                    x: centerX + mark.x - selected - size.width / 2, y: (trackHeight - size.height) / 2,
                    width: size.width, height: size.height
                )
                context.fill(
                    mark.isLong ? Path(rect) : Path(ellipseIn: rect),
                    with: .color(Color.textPrimary.opacity(mark.isLong ? 0.15 : 0.1))
                )
            }
        }
        .allowsHitTesting(false)
    }

    private var thumbGlowColor: Color {
        guard policy.timeSliderUsesCourseColoredThumb else {
            return Color.textPrimary
        }
        if case .inClass(let slots) = viewModel.currentState, let slot = slots.first(where: { !$0.isCancelled }) {
            return slot.color
        }
        return Color.textPrimary
    }
}
