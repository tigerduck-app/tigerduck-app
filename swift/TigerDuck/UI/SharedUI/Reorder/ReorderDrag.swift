import SwiftUI
import UIKit

@Observable
final class ReorderDrag {
    /// A place outside the item's own row, column or grid that takes what is let go over it.
    struct Place {
        let centre: CGPoint
        let take: () -> Void
    }

    let layout: ReorderLift.Layout
    private(set) var lift: ReorderLift?
    private(set) var heldID: String?
    private(set) var liftedID: String?
    private(set) var grabFromCentre = CGSize.zero
    @ObservationIgnored var frames: [String: CGRect] = [:]
    @ObservationIgnored private var grab = CGPoint.zero
    @ObservationIgnored private var finger = CGPoint.zero
    @ObservationIgnored private var scrolled = CGSize.zero
    @ObservationIgnored private var handOver: (() -> Void)?

    init(_ layout: ReorderLift.Layout) {
        self.layout = layout
    }

    func pickUp(_ id: String, among ids: [String], at point: CGPoint) -> Bool {
        guard lift == nil, let lift = ReorderLift(id, among: ids, frames: frames, layout: layout) else { return false }
        (grab, finger, scrolled) = (point, point, .zero)
        let frame = frames[id] ?? .zero
        grabFromCentre = CGSize(width: point.x - frame.midX, height: point.y - frame.midY)
        self.lift = lift
        liftedID = id
        withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .snappy(duration: 0.2)) { heldID = id }
        return true
    }

    /// Where the finger holds an item, until the item is on its way back to its own place.
    var point: CGPoint? { lift == nil ? nil : finger }

    func move(to point: CGPoint) {
        finger = point
        follow()
    }

    func scroll(by distance: CGSize) {
        scrolled.width += distance.width
        scrolled.height += distance.height
        follow()
    }

    private func follow() {
        guard lift?.isLanding == false else { return }
        lift?.move(by: CGSize(width: finger.x - grab.x + scrolled.width, height: finger.y - grab.y + scrolled.height))
    }

    func putBack() {
        guard lift?.isLanding == false else { return }
        lift?.goBack()
        finger = grab
        land()
    }

    func drop(elsewhere place: Place? = nil, onMove: @escaping (_ id: String, _ target: String) -> Void) {
        guard let lift, !lift.isLanding else { return }
        if let place {
            handOver = place.take
            return land(at: place.centre)
        }
        if lift.target != lift.id { handOver = { onMove(lift.id, lift.target) } }
        finger = grab
        land()
    }

    private func land(at centre: CGPoint? = nil) {
        var landed = lift
        if let centre {
            landed?.land(by: CGSize(width: centre.x - finger.x, height: centre.y - finger.y))
        } else {
            landed?.land()
        }
        withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .snappy(duration: 0.28)) {
            lift = landed
            heldID = nil
        } completion: { [weak self, landed] in
            guard let self, lift == landed else { return }
            finish()
        }
    }

    func finish() { end(with: handOver) }

    func abandon() { end(with: nil) }

    private func end(with handOver: (() -> Void)?) {
        guard lift != nil else { return }
        self.handOver = nil
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            lift = nil
            liftedID = nil
            heldID = nil
            handOver?()
        }
    }
}

struct ReorderPlate {
    var shape: AnyShape
    var color = Color.backgroundPrimary
    var outset: CGFloat = 0
    var scale: CGFloat = 1.08
}

extension View {
    /// On the part of an item that takes the finger. Controls beside it, such as a remove button, stay outside.
    func reorderHandle(
        _ id: String,
        among ids: [String],
        in drag: ReorderDrag,
        hold: TimeInterval = 0.3,
        elsewhere: @escaping () -> ReorderDrag.Place? = { nil },
        onMove: @escaping (_ id: String, _ target: String) -> Void
    ) -> some View {
        gesture(HoldAndDrag(id: id, ids: ids, drag: drag, hold: hold, elsewhere: elsewhere, onMove: onMove))
    }

    /// On the whole item, outside its handle.
    func reorderItem(_ id: String, in drag: ReorderDrag, plate: ReorderPlate) -> some View {
        modifier(ReorderItem(id: id, drag: drag, plate: plate))
    }

    /// On the row, column or grid.
    func reorderArea(_ drag: ReorderDrag, ids: [String]) -> some View {
        modifier(ReorderArea(drag: drag, ids: ids))
    }
}

private struct HoldsLiftKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

private struct ReorderItem: ViewModifier {
    let id: String
    let drag: ReorderDrag
    let plate: ReorderPlate

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var holdsLift = false

    func body(content: Content) -> some View {
        let isLifted = drag.liftedID == id
        let isHeld = drag.heldID == id
        let shift = drag.lift?.shift(of: id) ?? .zero
        content
            .background {
                if isLifted {
                    plate.shape.fill(plate.color)
                        .shadow(color: .black.opacity(0.22), radius: 9, y: 5)
                        .padding(-plate.outset)
                        .opacity(isHeld ? 1 : 0)
                }
            }
            .scaleEffect(isHeld ? plate.scale : 1)
            .offset(isLifted ? drag.lift?.offset ?? .zero : .zero)
            .offset(shift)
            .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: shift)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { drag.frames[id] = $0 }
            .onPreferenceChange(HoldsLiftKey.self) { holdsLift = $0 }
            .zIndex(isLifted || holdsLift ? 1 : 0)
    }
}

private struct ReorderArea: ViewModifier {
    private struct Stage: Equatable {
        let target: String?
        let isLanding: Bool
    }

    let drag: ReorderDrag
    let ids: [String]

    func body(content: Content) -> some View {
        content
            .sensoryFeedback(trigger: Stage(target: drag.lift?.target, isLanding: drag.lift?.isLanding ?? false)) { old, new in
                guard new.target != nil else { return nil }
                if old.target == nil { return .impact(weight: .medium) }
                return new.isLanding ? .impact(weight: .light) : .selection
            }
            .preference(key: HoldsLiftKey.self, value: drag.liftedID != nil)
            .onChange(of: ids) { drag.abandon() }
            .onDisappear { drag.finish() }
    }
}

private struct HoldAndDrag: UIGestureRecognizerRepresentable {
    let id: String
    let ids: [String]
    let drag: ReorderDrag
    let hold: TimeInterval
    let elsewhere: () -> ReorderDrag.Place?
    let onMove: (String, String) -> Void

    func makeCoordinator(converter _: CoordinateSpaceConverter) -> EdgeScroll { EdgeScroll(drag: drag) }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let press = UILongPressGestureRecognizer()
        press.minimumPressDuration = hold
        press.delegate = context.coordinator
        return press
    }

    func handleUIGestureRecognizerAction(_ press: UILongPressGestureRecognizer, context: Context) {
        let point = context.converter.location(in: .global)
        if press.state == .began, drag.pickUp(id, among: ids, at: point) {
            context.coordinator.start(under: press)
            return
        }
        guard context.coordinator.isRunning else { return }
        switch press.state {
        case .changed:
            drag.move(to: point)
        case .ended:
            context.coordinator.stop()
            drag.drop(elsewhere: elsewhere(), onMove: onMove)
        case .cancelled, .failed:
            context.coordinator.stop()
            drag.putBack()
        default:
            break
        }
    }
}

private final class EdgeScroll: NSObject, UIGestureRecognizerDelegate {
    private static let zone: CGFloat = 56
    private static let pointsPerSecond: CGFloat = 700
    private static let pointsTowardEdge: CGFloat = 8

    private let drag: ReorderDrag
    private weak var press: UILongPressGestureRecognizer?
    private weak var scrollView: UIScrollView?
    private var link: CADisplayLink?
    private var farthestFrom = (start: CGFloat.zero, end: CGFloat.zero)

    var isRunning: Bool { link != nil }

    init(drag: ReorderDrag) {
        self.drag = drag
    }

    func gestureRecognizer(_: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        !(other is UIPanGestureRecognizer) && !(other.delegate is EdgeScroll)
    }

    func start(under press: UILongPressGestureRecognizer) {
        stop()
        self.press = press
        farthestFrom = (along(press), along(press))
        // The recognizer sits on the page's hosting view, outside the scroll view.
        scrollView = press.view?.hitTest(press.location(in: press.view), with: nil)?.enclosing(UIScrollView.self)
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let press, press.view?.window != nil, drag.lift?.isLanding == false else { return stop() }
        guard let scrollView else { return }
        farthestFrom = (max(farthestFrom.start, along(press)), min(farthestFrom.end, along(press)))
        let finger = press.location(in: scrollView)
        let shown = scrollView.bounds.inset(by: scrollView.adjustedContentInset)
        let most = Self.pointsPerSecond * (link.targetTimestamp - link.timestamp)
        var offset = scrollView.contentOffset
        if drag.layout == .row {
            offset.x += step(finger.x, from: shown.minX, to: shown.maxX, most: most)
            offset.x = min(offset.x, scrollView.contentSize.width - shown.width - scrollView.adjustedContentInset.left)
            offset.x = max(offset.x, -scrollView.adjustedContentInset.left)
        } else {
            offset.y += step(finger.y, from: shown.minY, to: shown.maxY, most: most)
            offset.y = min(offset.y, scrollView.contentSize.height - shown.height - scrollView.adjustedContentInset.top)
            offset.y = max(offset.y, -scrollView.adjustedContentInset.top)
        }
        let distance = CGSize(width: offset.x - scrollView.contentOffset.x, height: offset.y - scrollView.contentOffset.y)
        guard distance != .zero else { return }
        scrollView.contentOffset = offset
        drag.scroll(by: distance)
    }

    private func along(_ press: UILongPressGestureRecognizer) -> CGFloat {
        let point = press.location(in: nil)
        return drag.layout == .row ? point.x : point.y
    }

    private func step(_ finger: CGFloat, from start: CGFloat, to end: CGFloat, most: CGFloat) -> CGFloat {
        guard let press else { return 0 }
        let intoEnd = finger - (end - Self.zone), intoStart = start + Self.zone - finger
        if intoEnd > 0, along(press) - farthestFrom.end > Self.pointsTowardEdge { return most * min(intoEnd / Self.zone, 1) }
        if intoStart > 0, farthestFrom.start - along(press) > Self.pointsTowardEdge { return -most * min(intoStart / Self.zone, 1) }
        return 0
    }
}
