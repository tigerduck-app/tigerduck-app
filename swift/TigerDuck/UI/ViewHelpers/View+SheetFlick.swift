import SwiftUI

/// UIKit settles every downward drag from a sheet's large detent at its medium one, a very fast one
/// back at the large one, and offers no setting for it. While a drag on the root page is a flick,
/// the sheet offers only its large detent, so UIKit itself closes the sheet at the release.
enum SheetFlick {
    /// Points per second downward: a deliberate flick ends well above it, a slow drag well below.
    static let minimumSpeed: CGFloat = 1_200
    /// Points downward, so that a short jerk of the finger closes nothing.
    static let minimumTravel: CGFloat = 40

    static func closesSheet(speed: CGFloat, travel: CGFloat, startedAtTop: Bool, isLarge: Bool) -> Bool {
        isLarge && startedAtTop && speed >= minimumSpeed && travel >= minimumTravel
    }
}

extension View {
    /// Goes on the scroll view at the root of the sheet, whose detent selection is `detent`.
    func flickClosesSheet(at detent: PresentationDetent) -> some View {
        modifier(FlickClosesSheet(isLarge: detent == .large))
    }

    /// The sheet's medium and large detents, where `presentationDetents` would go.
    func flickableDetents(selection: Binding<PresentationDetent>) -> some View {
        modifier(FlickableDetents(selection: selection))
    }
}

private struct SheetIsFlickedKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

private struct FlickableDetents: ViewModifier {
    @Binding var selection: PresentationDetent
    @State private var isFlicked = false

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(SheetIsFlickedKey.self) { isFlicked = $0 }
            .presentationDetents(isFlicked ? [.large] : [.medium, .large], selection: $selection)
            .presentationBackground(Color.backgroundPrimary)
    }
}

private struct FlickClosesSheet: ViewModifier {
    let isLarge: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.hostWindow) private var hostWindow
    @GestureState private var isFingerDown = false
    @State private var isAtTop = true
    @State private var dragStart: (location: CGPoint, wasAtTop: Bool, wasLarge: Bool)?
    @State private var isFlicked = false
    @State private var lastFlickedSample: Date?

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top <= 1 } action: { _, atTop in
                isAtTop = atTop
            }
            // The sheet moves under the finger while UIKit drags it, so only the window's space
            // measures the finger.
            .simultaneousGesture(
                DragGesture(coordinateSpace: .global)
                    .updating($isFingerDown) { _, isDown, _ in isDown = true }
                    .onChanged { value in
                        if dragStart?.location != value.startLocation { dragStart = (value.startLocation, isAtTop, isLarge) }
                        guard let dragStart else { return }
                        isFlicked = closes(value, from: dragStart)
                        lastFlickedSample = isFlicked ? value.time : nil
                    }
                    .onEnded { value in
                        defer { dragStart = nil }
                        guard let dragStart, dragStart.location == value.startLocation else { return }
                        // UIKit already closes a sheet flicked in time, and passes a second
                        // dismissal on to the sheet under it. One whose steps came too late for
                        // its detents to change still closes here.
                        if closes(value, from: dragStart), !hostWindow.isClosingPresentation { dismiss() }
                    }
            )
            .task(id: lastFlickedSample) {
                // A finger that stops sends no more steps, and lifts without a flick.
                guard lastFlickedSample != nil, (try? await AppClock.sleep(until: .now + .milliseconds(100))) != nil else { return }
                if isFingerDown { isFlicked = false }
            }
            .task(id: isFingerDown) {
                // Both detents return once UIKit has settled the sheet.
                guard !isFingerDown, (try? await AppClock.sleep(until: .now + .seconds(1))) != nil else { return }
                isFlicked = false
            }
            .preference(key: SheetIsFlickedKey.self, value: isFlicked)
    }

    private func closes(_ value: DragGesture.Value, from start: (location: CGPoint, wasAtTop: Bool, wasLarge: Bool)) -> Bool {
        SheetFlick.closesSheet(
            speed: value.velocity.height, travel: value.translation.height, startedAtTop: start.wasAtTop,
            isLarge: start.wasLarge
        )
    }
}
