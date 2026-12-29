import SwiftUI
import UIKit

/// Holds a view's menu rows and preview shape behind it, where the page's `ContextMenuHost`
/// finds it on a long press.
struct ContextMenuAnchor: UIViewRepresentable {
    let sections: [ContextMenuSection]
    let shape: AnyShape
    let peek: ContextMenuPeek?
    let onLift: (Bool) -> Void

    func makeUIView(context: Context) -> ContextMenuAnchorView { ContextMenuAnchorView() }

    func updateUIView(_ view: ContextMenuAnchorView, context: Context) {
        view.sections = sections
        view.shape = shape
        view.peek = peek
        view.environment = context.environment
        view.onLift = onLift
        view.installHost()
    }
}

final class ContextMenuAnchorView: UIView {
    var sections: [ContextMenuSection] = []
    var shape = AnyShape(Rectangle())
    var peek: ContextMenuPeek?
    var environment = EnvironmentValues()
    var onLift: (Bool) -> Void = { _ in }

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used; this view is created programmatically") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        installHost()
    }

    /// Also on every update: SwiftUI can move a view to another page without leaving the window.
    func installHost() {
        if window != nil, let hostView { ContextMenuHost.install(on: hostView) }
    }

    /// The root view of the view controller showing this view, which carries the menu interaction.
    var hostView: UIView? {
        nearestViewController?.view
    }

    /// The part of the view on screen, in window coordinates, or nil when it is hidden.
    func visibleFrame(in window: UIWindow) -> CGRect? {
        var frame = convert(bounds, to: window)
        var view: UIView? = self
        while let current = view, current !== window {
            if current.isHidden || current.alpha < 0.01 { return nil }
            if current.clipsToBounds { frame = frame.intersection(current.convert(current.bounds, to: window)) }
            view = current.superview
        }
        return frame.isEmpty ? nil : frame
    }

    /// The shape decides too: conflicting courses' views each cover the whole cell.
    func contains(_ point: CGPoint, in window: UIWindow) -> Bool {
        visibleFrame(in: window)?.contains(point) == true && shape.path(in: bounds).contains(convert(point, from: window))
    }
}

/// One menu interaction per page. A long press opens the menu of the topmost anchor under the
/// finger, built once from that anchor's rows; nothing updates a menu while it is open.
final class ContextMenuHost: NSObject, UIContextMenuInteractionDelegate {
    /// UIContextMenuInteraction keeps its delegate weakly.
    private final class Interaction: UIContextMenuInteraction {
        let host: ContextMenuHost

        init(host: ContextMenuHost) {
            self.host = host
            super.init(delegate: host)
        }
    }

    private weak var pressed: ContextMenuAnchorView?
    private weak var pressedMenu: UIContextMenuConfiguration?
    private(set) weak var lifted: ContextMenuAnchorView?
    private var preview: UITargetedPreview?

    static func install(on view: UIView) {
        guard !view.interactions.contains(where: { $0 is Interaction }) else { return }
        view.addInteraction(Interaction(host: ContextMenuHost()))
    }

    /// The anchor of this host view drawn on top at the location. UIKit hit testing decides what is
    /// under the finger, so a sheet, a bar or a control over the anchor keeps the press.
    static func anchor(at location: CGPoint, in view: UIView) -> ContextMenuAnchorView? {
        guard let window = view.window else { return nil }
        let point = view.convert(location, to: window)
        guard let hit = window.hitTest(point, with: nil), pressReaches(view, from: hit) else { return nil }
        return view.anchorsInDrawingOrder().last { $0.hostView === view && $0.contains(point, in: window) }
    }

    /// iOS 18 hit tests SwiftUI content to a view inside the page that holds none of its anchors, so
    /// the press counts when the hit view's responder chain reaches the page before any control or
    /// text input, which takes its own long press.
    private static func pressReaches(_ view: UIView, from hit: UIView) -> Bool {
        var responder: UIResponder? = hit
        while let current = responder {
            if current === view { return true }
            if current is UIControl || current is UITextInput { return false }
            responder = current.next
        }
        return false
    }

    static func menu(_ sections: [ContextMenuSection]) -> UIMenu {
        UIMenu(children: sections.map { section in
            let group = UIMenu(title: section.title ?? "", options: .displayInline, children: section.rows.map { row in
                UIAction(
                    title: row.title, image: image(row.icon), attributes: row.isDestructive ? .destructive : []
                ) { _ in row.perform() }
            })
            if section.isIconRow { group.preferredElementSize = .small }
            return group
        })
    }

    /// UIKit tints template images, SF Symbols included, with the menu's tint, so a colored dot is
    /// drawn into a bitmap kept `.alwaysOriginal`.
    private static func image(_ icon: ContextMenuRow.Icon) -> UIImage? {
        switch icon {
        case let .symbol(name):
            return UIImage(systemName: name)
        case let .dot(color):
            let side: CGFloat = 16
            return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
                UIColor(color).setFill()
                context.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: side, height: side))
            }.withRenderingMode(.alwaysOriginal)
        }
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        preview = nil
        land()
        guard let view = interaction.view, let anchor = Self.anchor(at: location, in: view), anchor.sections.hasRows
        else { return nil }
        pressed = anchor
        let menu = Self.menu(anchor.sections)
        let page = anchor.peek.map { peek in { Self.controller(of: peek, over: anchor) } }
        let configuration = UIContextMenuConfiguration(identifier: nil, previewProvider: page) { _ in menu }
        pressedMenu = configuration
        return configuration
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configuration: UIContextMenuConfiguration,
        highlightPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? {
        guard configuration === pressedMenu else { return nil }
        // Asked again, the view is already hidden, and a new image would show what lies behind it.
        if let preview, lifted === pressed { return preview }
        preview = pressed.flatMap { anchor in interaction.view.flatMap { Self.preview(of: anchor, in: $0) } }
        if preview != nil, let pressed {
            pressed.onLift(true)
            lifted = pressed
        }
        return preview
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configuration: UIContextMenuConfiguration,
        dismissalPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? {
        preview?.target.container.window == nil ? nil : preview
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willPerformPreviewActionForMenuWith configuration: UIContextMenuConfiguration,
        animator: any UIContextMenuInteractionCommitAnimating
    ) {
        guard configuration === pressedMenu, let peek = pressed?.peek else { return }
        animator.addCompletion(peek.open)
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willEndFor configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        guard let animator else {
            preview = nil
            land()
            return
        }
        let (ending, endingPreview) = (lifted, preview)
        animator.addCompletion { [weak self, weak ending] in
            guard let self else { return }
            if preview === endingPreview { preview = nil }
            land(ending)
        }
    }

    private func land(_ anchor: ContextMenuAnchorView? = nil) {
        let landing = anchor ?? lifted
        landing?.onLift(false)
        if lifted === landing { lifted = nil }
    }

    /// UIKit scales the page down to leave room for the menu.
    private static func controller(of peek: ContextMenuPeek, over anchor: ContextMenuAnchorView) -> UIViewController {
        let controller = UIHostingController(rootView: peek.page().environment(\.self, anchor.environment))
        if let window = anchor.window {
            controller.preferredContentSize = CGSize(width: window.bounds.width, height: window.bounds.height * 0.6)
        }
        return controller
    }

    /// A still image of the pressed view in its own shape. A preview of the host view would hide
    /// the whole page while the menu is open, and the anchor itself draws nothing. The anchor holds
    /// the preview: it moves with the view when the page scrolls, and UIKit adds views to a
    /// preview's container, which a hosting controller's view does not take.
    private static func preview(of anchor: ContextMenuAnchorView, in view: UIView) -> UITargetedPreview? {
        guard let window = view.window, let shown = anchor.visibleFrame(in: window) else { return nil }
        let visible = view.convert(shown, from: window)
        guard let snapshot = view.resizableSnapshotView(from: visible, afterScreenUpdates: false, withCapInsets: .zero)
        else { return nil }
        let frame = anchor.convert(anchor.bounds, to: view)
        let parameters = UIPreviewParameters()
        parameters.backgroundColor = .clear
        let crop = CGAffineTransform(translationX: frame.minX - visible.minX, y: frame.minY - visible.minY)
        let outline = anchor.shape.path(in: CGRect(origin: .zero, size: frame.size)).applying(crop)
        parameters.visiblePath = UIBezierPath(cgPath: outline.cgPath)
        let center = anchor.convert(CGPoint(x: visible.midX, y: visible.midY), from: view)
        let target = UIPreviewTarget(container: anchor, center: center)
        return UITargetedPreview(view: snapshot, parameters: parameters, target: target)
    }
}

private extension UIView {
    /// Back to front: a view later in this order is drawn over an earlier one.
    func anchorsInDrawingOrder() -> [ContextMenuAnchorView] {
        subviews.flatMap { subview in
            [subview as? ContextMenuAnchorView].compactMap(\.self) + subview.anchorsInDrawingOrder()
        }
    }
}
