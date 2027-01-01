import SwiftUI

/// A popover takes about a second to close, most of it after the card is out of sight, and an open
/// asked for in that time is dropped.
struct CompactPopoverState: Equatable {
    fileprivate var isPresented = false
    fileprivate var isOnScreen = false
    fileprivate(set) var opensAgain = false

    var isShown: Bool { isPresented || isOnScreen }

    mutating func open() {
        if isShown { opensAgain = true } else { isPresented = true }
    }

    mutating func appeared() {
        isOnScreen = true
        opensAgain = false
    }

    mutating func close() {
        isPresented = false
        opensAgain = false
    }
}

extension View {
    func compactPopover(_ state: Binding<CompactPopoverState>, @ViewBuilder content: @escaping () -> some View) -> some View {
        popover(isPresented: state.isPresented, arrowEdge: .top) {
            content()
                .onAppear { state.wrappedValue.appeared() }
                .onDisappear { state.wrappedValue.isOnScreen = false }
                #if os(iOS)
                .background { ClosesWhileOpening { state.wrappedValue.close() } }
                #endif
                .presentationCompactAdaptation(.popover)
        }
        .onChange(of: state.wrappedValue) { _, now in
            if now.opensAgain, !now.isShown { state.wrappedValue = CompactPopoverState(isPresented: true) }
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
            guard let popover = nearestViewController?.popoverPresentationController, popover.presentedViewController.isBeingPresented,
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
