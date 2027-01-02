import ObjectiveC
import SwiftUI
import UIKit

/// Re-enables the system swipe-from-left-edge pop gesture app-wide, even on views that use
/// `.navigationBarBackButtonHidden(true)`. `NavigationStack` is backed by `UINavigationController`,
/// whose own delegate refuses `interactivePopGestureRecognizer` while the back button is hidden.
/// That would leave `Features/Bulletins/Components/BulletinDetailView.swift` and every feature
/// page `MoreFeatureDestination` pushes (`Features/More/MoreView.swift`) with no way back. The
/// gesture is allowed whenever the stack has something to pop. Every `UINavigationController`
/// inherits this, so a page that must not be swiped away takes `blocksSwipeBack(_:)`.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}

extension View {
    /// Hides the back button and keeps both ways back by swiping: from the left edge, and on
    /// iOS 26 from anywhere in the page.
    func hidesBackButtonKeepingSwipeBack() -> some View {
        navigationBarBackButtonHidden(true)
            .background { ContentSwipeKeeper().frame(width: 0, height: 0) }
    }

    /// For a list whose rows swipe right. iOS 26's swipe back from anywhere in the page competes with
    /// theirs: UIKit then takes a short swipe for a tap on the row, or a fast one for the way back.
    /// The swipe back from the left edge stays.
    func rowsSwipeRight() -> some View {
        background {
            SwipeBlocker(blocks: true) {
                if #available(iOS 26, *) { $0.interactiveContentPopGestureRecognizer } else { nil }
            }
            .frame(width: 0, height: 0)
        }
    }

    /// For a page that hides its back button and holds changes only its own buttons may end.
    func blocksSwipeBack(_ blocks: Bool) -> some View {
        background {
            SwipeBlocker(blocks: blocks) { $0.interactivePopGestureRecognizer }.frame(width: 0, height: 0)
        }
    }
}

private struct SwipeBlocker: UIViewControllerRepresentable {
    let blocks: Bool
    let swipe: (UINavigationController) -> UIGestureRecognizer?

    func makeUIViewController(context: Context) -> Blocker { Blocker(blocks: blocks, swipe: swipe) }
    func updateUIViewController(_ blocker: Blocker, context: Context) { blocker.blocks = blocks }

    /// Appears only once a swipe back to its page has ended, so it never cuts that swipe short.
    final class Blocker: UIViewController {
        var blocks: Bool { didSet { blocked?.isEnabled = !blocks } }
        private let swipe: (UINavigationController) -> UIGestureRecognizer?
        private weak var blocked: UIGestureRecognizer?

        init(blocks: Bool, swipe: @escaping (UINavigationController) -> UIGestureRecognizer?) {
            self.blocks = blocks
            self.swipe = swipe
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            blocked = navigationController.flatMap(swipe)
            blocked?.isEnabled = !blocks
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            blocked?.isEnabled = true
            blocked = nil
        }
    }
}

/// Keeps iOS 26's swipe from anywhere in the content (`interactiveContentPopGestureRecognizer`)
/// while its page is on screen.
private struct ContentSwipeKeeper: UIViewRepresentable {
    func makeUIView(context: Context) -> KeeperView { KeeperView() }
    func updateUIView(_ uiView: KeeperView, context: Context) {}

    final class KeeperView: UIView {
        private weak var navigationController: UINavigationController?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard #available(iOS 26, *) else { return }
            if window != nil, navigationController == nil {
                navigationController = sequence(first: self as UIResponder, next: \.next)
                    .lazy.compactMap { $0 as? UINavigationController }.first
                navigationController.map(ContentPopDelegate.keep)
            } else if window == nil, let navigationController {
                ContentPopDelegate.release(navigationController)
                self.navigationController = nil
            }
        }
    }
}

/// Stands in for the content swipe's system delegate while any page that hides its back button is
/// on screen, then hands the swipe back. The system delegate refuses every touch while the back
/// button is hidden, through a private callback UIKit asks before the public
/// `gestureRecognizer(_:shouldReceive:)`. Only the public callbacks are passed on, so UIKit asks
/// those, and the system still orders the swipe against the gestures under the finger.
@available(iOS 26, *)
private final class ContentPopDelegate: NSObject, UIGestureRecognizerDelegate {
    nonisolated(unsafe) private static var key = 0
    private weak var navigationController: UINavigationController?
    nonisolated(unsafe) private weak var system: UIGestureRecognizerDelegate?
    private var pages = 0

    private init(navigationController: UINavigationController, system: UIGestureRecognizerDelegate?) {
        self.navigationController = navigationController
        self.system = system
    }

    static func keep(_ navigationController: UINavigationController) {
        guard let swipe = navigationController.interactiveContentPopGestureRecognizer else { return }
        let delegate = objc_getAssociatedObject(navigationController, &key) as? ContentPopDelegate ?? {
            let delegate = ContentPopDelegate(navigationController: navigationController, system: swipe.delegate)
            objc_setAssociatedObject(navigationController, &key, delegate, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            swipe.delegate = delegate
            return delegate
        }()
        delegate.pages += 1
    }

    static func release(_ navigationController: UINavigationController) {
        guard let delegate = objc_getAssociatedObject(navigationController, &key) as? ContentPopDelegate else { return }
        delegate.pages -= 1
        guard delegate.pages == 0 else { return }
        if let swipe = navigationController.interactiveContentPopGestureRecognizer, swipe.delegate === delegate {
            swipe.delegate = delegate.system
        }
        objc_setAssociatedObject(navigationController, &key, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        (navigationController?.viewControllers.count ?? 0) > 1
            && system?.gestureRecognizerShouldBegin?(gestureRecognizer) != false
    }

    nonisolated override func responds(to aSelector: Selector!) -> Bool {
        super.responds(to: aSelector) || forwards(aSelector)
    }

    nonisolated override func forwardingTarget(for aSelector: Selector!) -> Any? {
        forwards(aSelector) ? system : super.forwardingTarget(for: aSelector)
    }

    nonisolated private func forwards(_ selector: Selector) -> Bool {
        !NSStringFromSelector(selector).hasPrefix("_") && system?.responds(to: selector) == true
    }
}
