import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// The class table tab's long press, which opens the switcher next to the tab, and double tap,
/// which goes back to the class table shown before, or within 1.5 s of the last double tap shows
/// the next one, and the long press of the tabs in `quickActions`. `TabView` has no gesture API
/// for its items, so they go on the system tab bar, where a tab is found by its title. Put it
/// behind the `TabView`.
struct ClassTableTabBarGestures: UIViewRepresentable {
    let tabTitle: String?
    let isShowingClassTable: Bool
    let store: ImportedClassTableStore
    let userName: String
    let showClassTable: () -> Void
    var quickActions: [TabBarQuickAction] = []

    func makeCoordinator() -> ClassTableTabBarHandler {
        ClassTableTabBarHandler(store: store)
    }

    func makeUIView(context: Context) -> TabBarFinder {
        TabBarFinder(handler: context.coordinator)
    }

    func updateUIView(_ view: TabBarFinder, context: Context) {
        let handler = context.coordinator
        handler.tabTitle = tabTitle
        handler.isShowingClassTable = isShowingClassTable
        handler.store = store
        handler.userName = userName
        handler.actions = TabBarActions(
            showClassTable: showClassTable, requestImport: context.environment.requestClassTableImport,
            requestShare: context.environment.requestClassTableShare, quick: quickActions
        )
        view.attach()
        if isShowingClassTable {
            DispatchQueue.main.async { [weak handler] in handler?.logIfTabMissing() }
        }
    }

    static func dismantleUIView(_ view: TabBarFinder, coordinator: ClassTableTabBarHandler) {
        coordinator.detach()
    }
}

/// The one action a long press offers on another tab.
struct TabBarQuickAction {
    let tabTitle: String
    let title: String
    let symbol: String
    let run: () -> Void
}

struct TabBarActions {
    var showClassTable: () -> Void = {}
    var requestImport: () -> Void = {}
    var requestShare: (() -> Void)?
    var quick: [TabBarQuickAction] = []
}

/// Hands the handler the window's tab bar controller, which the `TabView` may add after this view
/// joins the window.
final class TabBarFinder: UIView {
    let handler: ClassTableTabBarHandler

    init(handler: ClassTableTabBarHandler) {
        self.handler = handler
        super.init(frame: .zero)
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        attach()
        DispatchQueue.main.async { [weak self] in self?.attach() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        attach()
    }

    func attach() {
        guard let controller = Self.tabBarController(in: window?.rootViewController) else { return }
        handler.attach(to: controller)
    }

    private static func tabBarController(in controller: UIViewController?) -> UITabBarController? {
        guard let controller else { return nil }
        if let tabs = controller as? UITabBarController { return tabs }
        return controller.children.lazy.compactMap { tabBarController(in: $0) }.first
    }
}

final class ClassTableTabBarHandler: NSObject, UIContextMenuInteractionDelegate, UIGestureRecognizerDelegate {
    var tabTitle: String?
    var isShowingClassTable = false
    var store: ImportedClassTableStore
    var userName = ""
    var actions = TabBarActions()

    private(set) weak var bar: UIView?
    private var pressedTab: CGRect?
    private var attachedInteractions: (menu: UIContextMenuInteraction, doubleTap: ClassTableTabDoubleTap)?
    private var hasLoggedMissingTab = false
    private var lastDoubleTap: ContinuousClock.Instant?

    static let cyclingWindow: Duration = .milliseconds(1500)

    init(store: ImportedClassTableStore) {
        self.store = store
    }

    /// The controller's tab bar, or on iPad, where that bar stays out of the window, the list of
    /// tabs in the floating bar at the top.
    func attach(to controller: UITabBarController) {
        let tabBar = controller.tabBar
        let shown: UIView? = tabBar.window != nil ? tabBar : floatingTabs(in: controller)
        guard let bar = shown, bar !== self.bar else { return }
        detach()
        self.bar = bar
        let interaction = UIContextMenuInteraction(delegate: self)
        bar.addInteraction(interaction)

        let doubleTap = ClassTableTabDoubleTap(target: self, action: #selector(didDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.isShowingClassTable = { [weak self] in self?.isShowingClassTable ?? false }
        doubleTap.delaysTouchesEnded = false
        doubleTap.cancelsTouchesInView = false
        doubleTap.delegate = self
        bar.addGestureRecognizer(doubleTap)
        attachedInteractions = (interaction, doubleTap)
    }

    func detach() {
        if let attachedInteractions {
            bar?.removeInteraction(attachedInteractions.menu)
            bar?.removeGestureRecognizer(attachedInteractions.doubleTap)
        }
        attachedInteractions = nil
        bar = nil
    }

    func classTableTabFrame() -> CGRect? {
        tabTitle.flatMap(frame(ofTabTitled:))
    }

    func frame(ofTabTitled title: String) -> CGRect? {
        guard let bar, let item = Self.item(titled: title, in: bar, skipping: []) else { return nil }
        return item.convert(item.bounds, to: bar)
    }

    private func floatingTabs(in controller: UITabBarController) -> UIView? {
        let pages = Set(controller.children.compactMap(\.viewIfLoaded).map(ObjectIdentifier.init))
        let titles = [tabTitle].compactMap { $0 } + actions.quick.map(\.tabTitle)
        let item = titles.lazy.compactMap { Self.item(titled: $0, in: controller.view, skipping: pages) }.first
        return item.flatMap { sequence(first: $0, next: \.superview).first { $0 is UICollectionView } }
    }

    /// Finding the tab leans on how UIKit draws its bar, so a miss while the class table tab is
    /// selected, when the bar must show it, is logged once.
    func logIfTabMissing() {
        guard tabTitle != nil, classTableTabFrame() == nil, !hasLoggedMissingTab else { return }
        hasLoggedMissingTab = true
        AppLogger.breadcrumb("class table tab not found", category: "classTableTabBar")
    }

    func doubleTapped(at location: CGPoint, startedOnClassTable: Bool, now: ContinuousClock.Instant = .now) {
        guard startedOnClassTable, classTableTabFrame()?.contains(location) == true else { return }
        defer { lastDoubleTap = now }
        if let lastDoubleTap, now - lastDoubleTap <= Self.cyclingWindow {
            store.showNext()
        } else {
            store.showPrevious()
        }
    }

    static func menu(
        _ sections: [[ClassTableSwitcherEntry]],
        opensUpward: Bool,
        choose: @escaping (ClassTableSwitcherEntry) -> Void
    ) -> UIMenu {
        let ordered = opensUpward ? sections : sections.reversed().map { $0.reversed() }
        return UIMenu(children: ordered.map { section in
            UIMenu(options: .displayInline, children: section.map { item($0, choose: choose) })
        })
    }

    private static func item(_ entry: ClassTableSwitcherEntry, choose: @escaping (ClassTableSwitcherEntry) -> Void) -> UIMenuElement {
        if case .others(let people) = entry {
            return UIMenu(title: entry.title, children: people.map { item($0, choose: choose) })
        }
        return UIAction(
            title: entry.title,
            image: entry.symbol.flatMap(UIImage.init(systemName:)),
            state: entry.isShown ? .on : .off
        ) { _ in choose(entry) }
    }

    @objc private func didDoubleTap(_ recognizer: ClassTableTabDoubleTap) {
        guard recognizer.state == .ended else { return }
        doubleTapped(at: recognizer.location(in: bar), startedOnClassTable: recognizer.startedOnClassTable)
    }

    /// The bar's items have no public view, so a tab is the view whose label shows its title. iOS 26
    /// draws an iPhone tab twice, a selected look under the plain one, and the last match is plain.
    private static func item(titled title: String, in view: UIView, skipping skipped: Set<ObjectIdentifier>) -> UIView? {
        var found: UIView?
        for subview in view.subviews where !subview.isHidden && !skipped.contains(ObjectIdentifier(subview)) {
            if (subview as? UILabel)?.text == title {
                found = view
            } else if let deeper = item(titled: title, in: subview, skipping: skipped) {
                found = deeper
            }
        }
        return found
    }

    /// UIKit draws a pressed preview on a platter as large as the preview's view, square unless a
    /// path says otherwise, and lifts it away from the bar, which would draw the tab a second time.
    /// A clear stand-in with no height, on the tab's edge that faces the menu, leaves the platter
    /// nothing to draw and still anchors the menu on the tab.
    private func preview() -> UITargetedPreview? {
        guard let bar, bar.window != nil, let frame = pressedTab else { return nil }
        let parameters = UIPreviewParameters()
        parameters.backgroundColor = .clear
        parameters.shadowPath = UIBezierPath()
        return UITargetedPreview(
            view: UIView(frame: CGRect(x: 0, y: 0, width: frame.width, height: 0)),
            parameters: parameters,
            target: UIPreviewTarget(
                container: bar, center: CGPoint(x: frame.midX, y: Self.isAtBottom(bar) ? frame.minY : frame.maxY)
            )
        )
    }

    private static func isAtBottom(_ bar: UIView) -> Bool {
        let window = bar.window
        return bar.convert(bar.bounds, to: window).midY > (window?.bounds.midY ?? 0)
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let bar else { return nil }
        guard let classTable = classTableTabFrame(), classTable.contains(location) else {
            return quickActionMenu(at: location)
        }
        pressedTab = classTable
        let opensUpward = Self.isAtBottom(bar)
        let configuration = UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            guard let self else { return nil }
            return Self.menu(
                ClassTableSwitcherEntry.sections(
                    in: self.store, userName: self.userName, first: self.actions.requestShare == nil ? nil : .shareClassTable
                ),
                opensUpward: opensUpward
            ) { [weak self] entry in
                guard let self else { return }
                self.actions.showClassTable()
                DispatchQueue.main.async {
                    entry.choose(in: self.store, requestImport: self.actions.requestImport, requestShare: self.actions.requestShare ?? {})
                }
            }
        }
        configuration.preferredMenuElementOrder = .fixed
        return configuration
    }

    private func quickActionMenu(at location: CGPoint) -> UIContextMenuConfiguration? {
        for action in actions.quick {
            guard let frame = frame(ofTabTitled: action.tabTitle), frame.contains(location) else { continue }
            pressedTab = frame
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in Self.menu(action) }
        }
        return nil
    }

    static func menu(_ action: TabBarQuickAction) -> UIMenu {
        UIMenu(children: [UIAction(title: action.title, image: UIImage(systemName: action.symbol)) { _ in
            DispatchQueue.main.async(execute: action.run)
        }])
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configuration: UIContextMenuConfiguration,
        highlightPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? {
        preview()
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configuration: UIContextMenuConfiguration,
        dismissalPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? {
        preview()
    }

    /// The bar's own recognizers select and drag between tabs; the double tap only watches.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}

final class ClassTableTabDoubleTap: UITapGestureRecognizer {
    var isShowingClassTable: () -> Bool = { false }
    private(set) var startedOnClassTable = false
    private var hasStarted = false

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if !hasStarted {
            hasStarted = true
            startedOnClassTable = isShowingClassTable()
        }
        super.touchesBegan(touches, with: event)
    }

    override func reset() {
        super.reset()
        hasStarted = false
    }
}
