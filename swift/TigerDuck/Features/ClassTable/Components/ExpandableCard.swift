import SwiftUI
import TigerDuckCore

/// One of the two cards of an `EmphasisCards` row. When its value does not fit on one line, a tap or
/// a held press opens the card under an `expandableCardHost()` to show all of it: across the row
/// over the other card, or, where the cards stack, taller in place, pushing the views after it down.
struct ExpandableCard: View {
    let label: String
    let value: String
    var spokenValue: String? = nil
    var isChanged = false
    /// The side of the row the card rests on, from which it opens.
    let edge: HorizontalEdge
    /// Set, opening the card copies the value too, and a card whose value fits only copies.
    var copy: (hint: LocalizedStringResource, toast: LocalizedStringResource)? = nil
    let policy: VisualStylePolicy

    @Environment(CardExpansion.self) private var expansion: CardExpansion?
    @Environment(\.emphasisCardsWidth) private var rowWidth
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var slot: CGSize = .zero
    @State private var oneLineWidth: CGFloat = 0

    static func location(
        _ location: String, label: String, isChanged: Bool = false, policy: VisualStylePolicy
    ) -> ExpandableCard {
        ExpandableCard(
            label: label, value: location, isChanged: isChanged, edge: .leading,
            copy: (hint: "class_table_copy_location", toast: "class_table_location_copied"), policy: policy
        )
    }

    static func time(
        _ time: String, spoken: String, label: String, isChanged: Bool = false, policy: VisualStylePolicy
    ) -> ExpandableCard {
        ExpandableCard(
            label: label, value: time, spokenValue: spoken, isChanged: isChanged, edge: .trailing, policy: policy
        )
    }

    var body: some View {
        if dynamicTypeSize.stacksEmphasisCards {
            card.background { oneLineMeasure }
        } else {
            let isCovered = expansion?.open.map { $0 != edge } ?? false
            EmphasisCard(label: label, value: shown.orDash, isChanged: isChanged, policy: policy)
                .hidden()
                .onGeometryChange(for: CGSize.self) { $0.size } action: { slot = $0 }
                .background { oneLineMeasure }
                .overlay(alignment: Alignment(horizontal: edge == .leading ? .leading : .trailing, vertical: .top)) { card }
                .opacity(isCovered ? 0 : 1)
                .animation(animation, value: isCovered)
                .zIndex(expansion?.front == edge ? 1 : 0)
        }
    }

    private var card: some View {
        Group {
            if let copy {
                CopyableValue(
                    text: value, label: label, hint: copy.hint, toast: copy.toast, tap: tapped, holdDelay: Self.holdDelay
                ) { emphasisCard($0) }
            } else if canOpen {
                TapOrHoldButton(holdDelay: Self.holdDelay, action: { tapped {} }) { emphasisCard(value) }
            } else {
                emphasisCard(value)
            }
        }
        .animation(animation, value: isOpen)
        .onChange(of: isOpen) { if !isOpen { expansion?.close(edge) } }
    }

    private static let holdDelay = Duration.milliseconds(450)

    private func emphasisCard(_ value: String) -> some View {
        EmphasisCard(
            label: label, value: value, spokenValue: spokenValue, isChanged: isChanged,
            showsWhole: isOpen, lineWidth: lineWidth, edge: edge, policy: policy
        )
        .frame(width: isOpen ? rowWidth : nil)
        .fixedSize(horizontal: false, vertical: isOpen)
        .background(Color.backgroundPrimary, in: .rect(cornerRadius: TigerDuckTheme.CornerRadius.lg))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(CardExpansion.space)) } action: { frame in
            expansion?.cardMoved(
                edge, to: frame, overhang: dynamicTypeSize.stacksEmphasisCards ? 0 : max(0, frame.height - slot.height)
            )
        }
    }

    private var animation: Animation? { reduceMotion ? nil : .smoothSpring }

    private var oneLineMeasure: some View {
        Text(shown).font(EmphasisCard.valueFont).fixedSize().hidden()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { oneLineWidth = $0 }
    }

    private var shown: String { value.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var restingWidth: CGFloat? {
        dynamicTypeSize.stacksEmphasisCards ? rowWidth : (slot.width > 0 ? slot.width : nil)
    }

    private var lineWidth: CGFloat? { restingWidth.map { $0 - 2 * TigerDuckTheme.Spacing.md } }

    private var isCut: Bool {
        shown.contains(where: \.isNewline) || oneLineWidth > (lineWidth ?? .infinity) + 0.5
    }

    /// VoiceOver reads the whole value, so with it on no card opens.
    private var canOpen: Bool { expansion != nil && isCut && !voiceOver }

    private var isOpen: Bool { expansion?.open == edge && canOpen }

    private func tapped(_ copy: () -> Void) {
        if isOpen {
            expansion?.close(edge)
        } else {
            copy()
            if canOpen { expansion?.open(edge) }
        }
    }
}

@Observable
final class CardExpansion {
    static let space = "expandableCardHost"

    private(set) var open: HorizontalEdge?
    /// The card opened last, drawn over the other one until it has shrunk back.
    private(set) var front: HorizontalEdge?
    /// How far an open card drawn over the rows reaches below its resting place, which the
    /// sheet's scroll range takes in.
    private(set) var overhang: CGFloat = 0
    @ObservationIgnored private var cards: [HorizontalEdge: (frame: CGRect, overhang: CGFloat)] = [:]

    func open(_ edge: HorizontalEdge) {
        front = edge
        open = edge
    }

    func close(_ edge: HorizontalEdge) {
        if open == edge { open = nil }
    }

    func cardMoved(_ edge: HorizontalEdge, to frame: CGRect, overhang: CGFloat) {
        cards[edge] = (frame, overhang)
        let largest = cards.values.map(\.overhang).max() ?? 0
        if self.overhang != largest { self.overhang = largest }
    }

    func tapped(at location: CGPoint) {
        if let open, cards[open]?.frame.contains(location) != true { close(open) }
    }
}

extension View {
    /// Lets the cards on this sheet open, one at a time, and closes the open one on a tap anywhere else.
    func expandableCardHost() -> some View { modifier(ExpandableCardHost()) }
}

private struct ExpandableCardHost: ViewModifier {
    @State private var expansion = CardExpansion()

    func body(content: Content) -> some View {
        content
            .environment(expansion)
            .coordinateSpace(.named(CardExpansion.space))
            // Not `contentMargins` for the content: on iOS 18 a change of them scrolls the content
            // to offset zero. Safe area padding also shortens the scroll indicator's track, which
            // the indicators' margin gives back.
            .safeAreaPadding(.bottom, expansion.overhang)
            .contentMargins(.bottom, -expansion.overhang, for: .scrollIndicators)
            .simultaneousTapGesture(in: .named(CardExpansion.space)) { expansion.tapped(at: $0) }
    }
}
