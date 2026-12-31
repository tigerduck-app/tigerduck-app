import SwiftUI
import UIKit

extension View {
    /// Runs `action` once the push that shows the page has ended. A page pushed during another push,
    /// as from `onAppear`, ignores its first `scrollTo`.
    func onDidAppear(perform action: @escaping () -> Void) -> some View {
        background { DidAppearProbe(action: action).frame(width: 0, height: 0) }
    }
}

private struct DidAppearProbe: UIViewControllerRepresentable {
    let action: () -> Void

    func makeUIViewController(context: Context) -> Probe { Probe(action: action) }
    func updateUIViewController(_ probe: Probe, context: Context) { probe.action = action }

    final class Probe: UIViewController {
        var action: () -> Void

        init(action: @escaping () -> Void) {
            self.action = action
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            action()
        }
    }
}
