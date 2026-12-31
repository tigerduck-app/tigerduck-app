#if canImport(UIKit)
import SwiftUI
import UIKit

extension UIViewController {
    var topmostPresented: UIViewController {
        var top = self
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }

    /// Whether a link must leave what is up: an alert, a draft or a sheet kept over reminders.
    var holdsPresentation: Bool {
        var next = presentedViewController
        while let shown = next {
            if shown is UIAlertController || shown.isModalInPresentation || shown.viewIfLoaded?.holdsReminderKeep == true {
                return true
            }
            next = shown.presentedViewController
        }
        return false
    }

    func closePresentations(then: @escaping (_ closedAll: Bool) -> Void) {
        guard !holdsPresentation else { return then(false) }
        guard presentedViewController != nil else { return then(true) }
        dismiss(animated: true) { then(true) }
    }
}

/// A link closes the sheets of the window that opens its page, as with two iPad windows the first
/// foreground one may be the other (https://github.com/tigerduck-app/tigerduck-app/issues/676).
final class HostWindow {
    weak var window: UIWindow?

    private var rootOrForegroundRoot: UIViewController? { (window ?? Self.foreground)?.rootViewController }

    var isPresenting: Bool { rootOrForegroundRoot?.presentedViewController != nil }
    var holdsPresentation: Bool { rootOrForegroundRoot?.holdsPresentation == true }

    var topmostPresented: UIViewController? { rootOrForegroundRoot?.topmostPresented }

    func closePresentations(then: @escaping (_ closedAll: Bool) -> Void) {
        guard let root = rootOrForegroundRoot else { return then(true) }
        root.closePresentations(then: then)
    }

    func presentationsClosed() async {
        while let shown = rootOrForegroundRoot?.presentedViewController, !Task.isCancelled {
            await WindowChangeProbe.nextChange(of: shown.view)
        }
    }

    func afterPresentations(_ next: @escaping () -> Void) {
        Task {
            await presentationsClosed()
            next()
        }
    }

    func closingPresentationIsGone() async {
        while let view = closingPresentation?.viewIfLoaded, view.window != nil, !Task.isCancelled {
            await WindowChangeProbe.nextChange(of: view)
        }
    }

    var isClosingPresentation: Bool { closingPresentation != nil }

    private var closingPresentation: UIViewController? {
        var next = rootOrForegroundRoot?.presentedViewController
        while let shown = next, !shown.isBeingDismissed { next = shown.presentedViewController }
        return next
    }

    var mayBeForeground: Bool {
        guard let window, let foreground = Self.foreground else { return true }
        return window === foreground
    }

    static var foreground: UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }
        let scene = scenes.first { $0.windows.contains(where: \.isKeyWindow) }
            ?? scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return scene?.windows.first(where: \.isKeyWindow) ?? scene?.windows.first
    }
}

private final class WindowChangeProbe: UIView {
    private var onChange: (() -> Void)?
    private weak var addedIn: UIWindow?

    static func nextChange(of view: UIView) async {
        let probe = WindowChangeProbe(frame: .zero)
        probe.isHidden = true
        probe.isUserInteractionEnabled = false
        await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                view.addSubview(probe)
                probe.addedIn = probe.window
                probe.onChange = { done.resume() }
            }
        } onCancel: {
            Task { @MainActor in probe.fire() }
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window !== addedIn else { return }
        fire()
    }

    private func fire() {
        guard let onChange else { return }
        self.onChange = nil
        onChange()
        // Not inside the window change UIKit is making.
        Task { @MainActor in self.removeFromSuperview() }
    }
}

extension EnvironmentValues {
    @Entry var hostWindow = HostWindow()
}

extension View {
    func readsHostWindow(into host: HostWindow) -> some View {
        background(HostWindowReader(host: host))
    }

    func keptOverReminders(_ kept: Bool = true) -> some View {
        background { if kept { ReminderKeep() } }
    }
}

private struct ReminderKeep: UIViewRepresentable {
    final class Mark: UIView {}

    func makeUIView(context: Context) -> Mark {
        let mark = Mark()
        mark.isUserInteractionEnabled = false
        return mark
    }
    func updateUIView(_ view: Mark, context: Context) {}
}

private struct HostWindowReader: UIViewRepresentable {
    let host: HostWindow

    final class Probe: UIView {
        let host: HostWindow

        init(host: HostWindow) {
            self.host = host
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used; this view is created programmatically") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            host.window = window
        }
    }

    func makeUIView(context: Context) -> Probe { Probe(host: host) }
    func updateUIView(_ view: Probe, context: Context) {}
}

private extension UIView {
    var holdsReminderKeep: Bool { self is ReminderKeep.Mark || subviews.contains { $0.holdsReminderKeep } }
}
#endif
