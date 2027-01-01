import SwiftUI

extension View {
    func compactPopover(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> some View) -> some View {
        popover(isPresented: isPresented, arrowEdge: .top) {
            content()
                #if os(iOS)
                .background { ClosesWhileOpening { isPresented.wrappedValue = false } }
                #endif
                .presentationCompactAdaptation(.popover)
        }
    }
}

#if os(iOS)
/// UIKit drops a tap outside a popover that is still opening, about a second from a navigation bar,
/// though it can close one by then. The window's gesture recognizers still get the touch.
private struct ClosesWhileOpening: UIViewRepresentable {
    let close: () -> Void

    func makeUIView(context: Context) -> TouchView { TouchView(close: close) }
    func updateUIView(_ view: TouchView, context: Context) { view.close = close }

    final class TouchView: UIView {
        var close: () -> Void
        private lazy var touchDown = TouchDown { [weak self] in self?.touched($0) }

        init(close: @escaping () -> Void) {
            self.close = close
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used; this view is created programmatically") }

        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            window?.removeGestureRecognizer(touchDown)
            newWindow?.addGestureRecognizer(touchDown)
        }

        private func touched(_ touch: UITouch) {
            let controller = sequence(first: self as UIResponder, next: \.next).lazy.compactMap { $0 as? UIViewController }.first
            guard let popover = controller?.popoverPresentationController, popover.presentedViewController.isBeingPresented,
                  let card = popover.presentedView, !card.bounds.contains(touch.location(in: card))
            else { return }
            close()
        }
    }

    final class TouchDown: UIGestureRecognizer {
        private let began: (UITouch) -> Void

        init(began: @escaping (UITouch) -> Void) {
            self.began = began
            super.init(target: nil, action: nil)
            cancelsTouchesInView = false
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            touches.first.map(began)
            state = .failed
        }
    }
}
#endif
