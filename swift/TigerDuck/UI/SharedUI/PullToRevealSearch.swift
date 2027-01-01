import SwiftUI

/// The first row of a page's scroll view, folded under the navigation bar at rest. On a page without
/// a large title `.searchable` keeps its field on screen instead.
@MainActor
@Observable
final class SearchReveal {
    private(set) var isOpen = false
    private(set) var field = Field()
    /// What a page shorter than the screen lacks to scroll the field out of sight.
    private(set) var missingLength: CGFloat = 0
    fileprivate var staysOpen = false { didSet { stayingOpenChanged() } }

    struct Field: Equatable {
        var visibleShare: CGFloat = 0
        var lengthUnderBar: CGFloat = 0
        var isScrolledPast = false
    }

    @ObservationIgnored private weak var scrollView: UIScrollView?
    @ObservationIgnored private weak var row: UIView?
    @ObservationIgnored private var height: CGFloat = 0
    @ObservationIgnored private var phase = ScrollPhase.idle
    @ObservationIgnored private var isMovingAway = false
    @ObservationIgnored private var settlingPosition: CGFloat?

    /// Zero with the whole field on screen, and `height` with it just folded.
    private var position: CGFloat {
        get { scrollView.map { $0.contentOffset.y + $0.safeAreaInsets.top } ?? 0 }
        set { scrollView.map { $0.contentOffset.y = newValue - $0.safeAreaInsets.top } }
    }

    /// iOS 18 scrolls to offset zero when the content margins change, past the end of a short page.
    private var isPastTheEnd: Bool {
        guard let scrollView else { return false }
        let end = scrollView.contentSize.height + scrollView.adjustedContentInset.bottom - scrollView.bounds.height
        return scrollView.contentOffset.y > end + 0.5
    }

    fileprivate func rowWasLaidOut(_ row: UIView) {
        guard row.window != nil, let scrollView = row.enclosing(UIScrollView.self) else { return }
        self.row = row
        self.scrollView = scrollView
        scrollView.scrollsToTop = false
        measure()
        rest()
    }

    private func measure() {
        guard let scrollView, let row, row.window != nil else { return }
        let whole = row.enclosing(UICollectionViewCell.self) ?? row
        let measured = whole.convert(whole.bounds, to: scrollView).maxY
        guard measured > 0, abs(measured - height) >= 0.5 else { return }
        height = measured
        if !isOpen, phase == .idle, position < height {
            rest()
            position = height
        }
        updateField()
    }

    fileprivate func scrolled(by distance: CGFloat) {
        if distance != 0 { isMovingAway = distance > 0 }
        measure()
        guard height > 0 else { return }
        updateField()
        if let settlingPosition {
            guard abs(position - settlingPosition) < 1 else { return }
            self.settlingPosition = nil
        }
        guard phase != .interacting else { return rest() }
        if phase == .idle, missingLength > 0, isPastTheEnd { position = isOpen ? 0 : height }
        if position >= height {
            if isOpen, !staysOpen { isOpen = false }
        } else if !isOpen {
            guard scrollView is UICollectionView else { return settle() }
            if phase != .decelerating { position = height }
        }
        rest()
    }

    private func updateField() {
        guard height > 0, let row, let scrollView else { return }
        let isFolded = position > height - 0.5
        let hidden = isFolded ? height : max(0, position)
        let frame = row.convert(row.bounds, to: scrollView)
        // SwiftUI removes a text field its mask covers whole, and the keyboard goes with it.
        let mostCovered = max(0, frame.height - 1)
        let updated = Field(
            visibleShare: isFolded ? 0 : 1 - hidden / height,
            lengthUnderBar: min(mostCovered, max(0, hidden - frame.minY)),
            isScrolledPast: position > height + 0.5
        )
        if updated != field { field = updated }
    }

    fileprivate func phaseChanged(from old: ScrollPhase, to new: ScrollPhase) {
        phase = new
        if new == .interacting || old == .animating { settlingPosition = nil }
        guard new != .interacting, settlingPosition == nil, !staysOpen, height > 0 else { return rest() }
        if position >= height {
            isOpen = false
        } else if old == .interacting, new == .decelerating, isMovingAway {
            isOpen = true
        } else if old == .interacting || (new == .idle && isOpen) {
            return settleOnTheNearerSide()
        }
        rest()
    }

    private func settleOnTheNearerSide() {
        isOpen = position <= height / 2
        if position > 0 { settle() } else { rest() }
    }

    fileprivate func timeWasTapped() {
        guard height > 0 else { return }
        isOpen = true
        rest()
        settle()
    }

    private func stayingOpenChanged() {
        guard staysOpen else {
            scrolled(by: 0)
            if phase == .idle, isOpen { settleOnTheNearerSide() }
            return
        }
        isOpen = true
        rest()
        if position < height + 0.5 { settle() }
    }

    private func settle() {
        guard let scrollView, phase != .interacting else { return }
        let target = isOpen ? 0 : height
        guard abs(position - target) >= 1 else { return rest() }
        settlingPosition = target
        scrollView.setContentOffset(
            CGPoint(x: scrollView.contentOffset.x, y: target - scrollView.safeAreaInsets.top), animated: true
        )
    }

    /// SwiftUI leaves a List's own inset alone and writes a ScrollView's on every update, so only a
    /// List rests on an inset. A pinned section header stops at the inset, so a list scrolled on has
    /// none.
    private func rest() {
        guard let scrollView, height > 0 else { return }
        let safeArea = scrollView.safeAreaInsets
        let range = scrollView.contentSize.height + safeArea.top + safeArea.bottom - scrollView.bounds.height
        let missing = max(0, height - range)
        guard scrollView is UICollectionView else {
            if abs(missingLength - missing) >= 0.5 { missingLength = missing }
            return
        }
        let isComingBack = phase == .decelerating && !isMovingAway && position < 2 * height
        let restsFolded = !isOpen && settlingPosition == nil && phase != .interacting
            && (isComingBack || position < height + 0.5)
        let inset = UIEdgeInsets(top: restsFolded ? -height : 0, left: 0, bottom: missing, right: 0)
        if scrollView.contentInset != inset { scrollView.contentInset = inset }
    }
}

extension View {
    /// On the scroll view whose first row is the field `revealed(by:)` marks.
    func pullToRevealSearch(_ search: SearchReveal, isActive: Bool) -> some View {
        modifier(PullToRevealSearch(search: search, isActive: isActive))
    }

    func revealed(by search: SearchReveal) -> some View {
        mask { Rectangle().padding(.top, search.field.lengthUnderBar) }
            .opacity(search.field.visibleShare)
            .background(SearchRowAnchor(search: search))
    }
}

extension SearchField {
    /// The field as a list's row under the page's title.
    func listRow(revealedBy search: SearchReveal) -> some View {
        padding(.horizontal, TigerDuckTheme.Spacing.lg).clearRow(revealedBy: search)
    }

    /// The field above the sections of a grouped list, which insets its rows itself. On iOS 26 the
    /// list rounds its sections more than the field, so the space under the field is the row's.
    func groupedListRow(revealedBy search: SearchReveal) -> some View {
        Section { clearRow(revealedBy: search, bottom: TigerDuckTheme.Spacing.sm) }
            .listSectionSpacing(0)
    }
}

private extension View {
    func clearRow(revealedBy search: SearchReveal, bottom: CGFloat = 0) -> some View {
        revealed(by: search)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: TigerDuckTheme.Spacing.md, leading: 0, bottom: bottom, trailing: 0))
    }

    /// UIKit takes the folded field for content under the bar and sets the bar off from it.
    @ViewBuilder
    func barBackground(isHidden: Bool) -> some View {
        let bar = toolbarBackgroundVisibility(isHidden ? .hidden : .automatic, for: .navigationBar)
        if #available(iOS 26, *) {
            bar.scrollEdgeEffectHidden(isHidden, for: .top)
        } else {
            bar
        }
    }
}

private struct PullToRevealSearch: ViewModifier {
    let search: SearchReveal
    let isActive: Bool

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControlEnabled

    func body(content: Content) -> some View {
        content
            .contentMargins(.bottom, search.missingLength > 0 ? search.missingLength : nil, for: .scrollContent)
            .onScrollGeometryChange(for: Geometry.self) { geometry in
                Geometry(offset: geometry.contentOffset.y, length: geometry.contentSize.height, top: geometry.contentInsets.top)
            } action: { old, new in
                search.scrolled(by: new.offset - old.offset)
            }
            .background(TimeTapCatcher(search: search).ignoresSafeArea())
            .scrollDismissesKeyboard(.immediately)
            .barBackground(isHidden: !search.field.isScrolledPast)
            .onScrollPhaseChange { old, new in search.phaseChanged(from: old, to: new) }
            .onChange(of: isActive || voiceOverEnabled || switchControlEnabled, initial: true) { _, staysOpen in
                search.staysOpen = staysOpen
            }
    }

    private struct Geometry: Equatable {
        let offset: CGFloat
        let length: CGFloat
        let top: CGFloat
    }
}

/// UIKit answers a tap on the time through a scroll view, and one whose content is already at its
/// top gets none, so this one hears the tap in the page's place.
private struct TimeTapCatcher: UIViewRepresentable {
    let search: SearchReveal

    func makeCoordinator() -> Coordinator { Coordinator(search: search) }

    func makeUIView(context: Context) -> UIScrollView {
        let catcher = UIScrollView()
        catcher.delegate = context.coordinator
        catcher.contentSize.height = 10_000
        catcher.contentOffset.y = 1
        catcher.contentInsetAdjustmentBehavior = .never
        catcher.showsVerticalScrollIndicator = false
        catcher.accessibilityElementsHidden = true
        if #available(iOS 26, *) { catcher.topEdgeEffect.isHidden = true }
        return catcher
    }

    func updateUIView(_ catcher: UIScrollView, context: Context) {}

    final class Coordinator: NSObject, UIScrollViewDelegate {
        private let search: SearchReveal

        init(search: SearchReveal) { self.search = search }

        func scrollViewShouldScrollToTop(_ scrollView: UIScrollView) -> Bool {
            search.timeWasTapped()
            return false
        }
    }
}

private struct SearchRowAnchor: UIViewRepresentable {
    let search: SearchReveal

    func makeUIView(context: Context) -> Anchor { Anchor(search: search) }
    func updateUIView(_ anchor: Anchor, context: Context) {}

    final class Anchor: UIView {
        private let search: SearchReveal

        init(search: SearchReveal) {
            self.search = search
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            search.rowWasLaidOut(self)
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            search.rowWasLaidOut(self)
        }
    }
}
