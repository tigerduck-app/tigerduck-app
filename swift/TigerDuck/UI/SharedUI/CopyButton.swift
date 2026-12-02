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
    @State private var pressEnd: Task<Void, Never>?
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
            .onDisappear {
                hold?.cancel()
                pressEnd?.cancel()
            }
        }
    }

    private func act() { tap(copy) }

    private func copy() {
        Pasteboard.copy(text)
        copies += 1
        showToast(toast)
    }

    /// A scroll that takes a press ends it with no lift, so a held press that acted is over once
    /// its lift has had `liftGrace` to arrive; a finger that slides out and back in sooner keeps it.
    private static var liftGrace: Duration { .milliseconds(300) }

    private func pressChanged(_ pressed: Bool) {
        isPressed = pressed
        if pressed {
            pressEnd?.cancel()
            guard !actedOnHold, let holdDelay else { return }
            hold = Task {
                do { try await AppClock.sleep(until: .now + holdDelay) } catch { return }
                guard !Task.isCancelled else { return }
                actedOnHold = true
                act()
            }
        } else {
            hold?.cancel()
            pressEnd = Task {
                do { try await AppClock.sleep(until: .now + Self.liftGrace) } catch { return }
                guard !Task.isCancelled else { return }
                actedOnHold = false
            }
        }
    }

    private func released() {
        hold?.cancel()
        if actedOnHold {
            actedOnHold = false
        } else {
            act()
        }
    }
}
