import SwiftUI

/// Copies `text` and says so with `toast` through the nearest `toastHost()` above it, and the
/// success haptic.
struct CopyButton<Label: View>: View {
    let text: String
    let toast: LocalizedStringResource
    /// What a tap does with the copy; the default copies.
    var tap: (_ copy: () -> Void) -> Void = { $0() }
    /// Set, a press held this long acts as a tap does before the finger lifts, and the label
    /// shrinks a little while pressed.
    var holdDelay: Duration? = nil
    @ViewBuilder let label: () -> Label

    @Environment(\.showToast) private var showToast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var copies = 0
    @State private var isPressed = false
    @State private var hold: Task<Void, Never>?
    @State private var pressEnded: Date?
    @State private var actedOnHold = false

    var body: some View {
        if holdDelay == nil {
            Button(action: act) { label() }
                .sensoryFeedback(.success, trigger: copies)
        } else {
            Button(action: released) {
                label()
                    .contentShape(Rectangle())
                    .scaleEffect(isPressed ? 0.97 : 1)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isPressed)
            }
            .buttonStyle(ScrollSafeButtonStyle(onPressChanged: pressChanged))
            .sensoryFeedback(.success, trigger: copies)
            .onDisappear { hold?.cancel() }
        }
    }

    private func act() { tap(copy) }

    private func copy() {
        Pasteboard.copy(text)
        copies += 1
        showToast(toast)
    }

    /// The lift that ends a press arrives within `liftGrace` of it, so an action later than that
    /// is a new one, even when a scroll took the held press and no lift came.
    private static var liftGrace: TimeInterval { 0.1 }

    private func pressChanged(_ pressed: Bool) {
        isPressed = pressed
        hold?.cancel()
        guard pressed else {
            pressEnded = AppClock.now()
            return
        }
        actedOnHold = false
        guard let holdDelay else { return }
        hold = Task {
            do { try await AppClock.sleep(until: .now + holdDelay) } catch { return }
            guard !Task.isCancelled else { return }
            actedOnHold = true
            act()
        }
    }

    private func released() {
        hold?.cancel()
        let liftsHeldPress = actedOnHold
            && (isPressed || pressEnded.map { AppClock.now().timeIntervalSince($0) < Self.liftGrace } == true)
        actedOnHold = false
        if !liftsHeldPress { act() }
    }
}
