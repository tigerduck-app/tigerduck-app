import SwiftUI
import TigerDuckCore

/// A tap or a held press copies the location and, when it does not fit on one line, opens the
/// card under a `locationCardHost()` to show all of it: across the row over the time card, or,
/// where the cards stack, taller in place, pushing the time card down.
struct LocationCard: View {
    let label: String
    let location: String
    var isChanged = false
    let policy: VisualStylePolicy

    @Environment(LocationCardExpansion.self) private var expansion: LocationCardExpansion?
    @Environment(\.emphasisCardsWidth) private var rowWidth
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var slot: CGSize = .zero
    @State private var oneLineWidth: CGFloat = 0

    var body: some View {
        if dynamicTypeSize.stacksEmphasisCards {
            card.background { oneLineMeasure }
        } else {
            EmphasisCard(label: label, value: shown.isEmpty ? "—" : shown, isChanged: isChanged, policy: policy)
                .hidden()
                .onGeometryChange(for: CGSize.self) { $0.size } action: { slot = $0 }
                .background { oneLineMeasure }
                .overlay(alignment: .topLeading) { card }
                .zIndex(Self.overTheTimeCard)
        }
    }

    private static let overTheTimeCard: Double = 1

    private var card: some View {
        CopyableValue(
            text: location, label: label, hint: "class_table_copy_location", toast: "class_table_location_copied",
            tap: tapped, holdDelay: .milliseconds(450)
        ) { value in
            EmphasisCard(
                label: label, value: value, isChanged: isChanged, showsWhole: isOpen, lineWidth: lineWidth, policy: policy
            )
            .frame(width: isOpen ? rowWidth : nil)
            .fixedSize(horizontal: false, vertical: isOpen)
            .background(Color.backgroundPrimary, in: .rect(cornerRadius: TigerDuckTheme.CornerRadius.lg))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(LocationCardExpansion.space)) } action: { frame in
                expansion?.cardMoved(
                    to: frame, overhang: dynamicTypeSize.stacksEmphasisCards ? 0 : max(0, frame.height - slot.height)
                )
            }
        }
        .animation(reduceMotion ? nil : .smoothSpring, value: isOpen)
    }

    private var oneLineMeasure: some View {
        Text(shown).font(EmphasisCard.valueFont).fixedSize().hidden()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { oneLineWidth = $0 }
    }

    private var shown: String { location.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var restingWidth: CGFloat? {
        dynamicTypeSize.stacksEmphasisCards ? rowWidth : (slot.width > 0 ? slot.width : nil)
    }

    private var lineWidth: CGFloat? { restingWidth.map { $0 - 2 * TigerDuckTheme.Spacing.md } }

    private var isCut: Bool {
        shown.contains(where: \.isNewline) || oneLineWidth > (lineWidth ?? .infinity) + 0.5
    }

    /// VoiceOver reads the whole location, so with it on the card only copies.
    private var isOpen: Bool { expansion?.isOpen == true && isCut && !voiceOver }

    private func tapped(_ copy: () -> Void) {
        guard let expansion else { return copy() }
        if isOpen {
            expansion.isOpen = false
        } else {
            copy()
            expansion.isOpen = isCut && !voiceOver
        }
    }
}

@Observable
final class LocationCardExpansion {
    static let space = "locationCardHost"

    var isOpen = false
    /// How far an open card drawn over the rows reaches below its resting place, which the
    /// sheet's scroll range takes in.
    private(set) var overhang: CGFloat = 0
    @ObservationIgnored private(set) var cardFrame: CGRect = .zero

    func cardMoved(to frame: CGRect, overhang: CGFloat) {
        cardFrame = frame
        if self.overhang != overhang { self.overhang = overhang }
    }
}

extension View {
    /// Lets the location card on this sheet open, and closes it on a tap anywhere else.
    func locationCardHost() -> some View { modifier(LocationCardHost()) }
}

private struct LocationCardHost: ViewModifier {
    @State private var expansion = LocationCardExpansion()

    func body(content: Content) -> some View {
        content
            .environment(expansion)
            .coordinateSpace(.named(LocationCardExpansion.space))
            // Not `contentMargins` for the content: on iOS 18 a change of them scrolls the content
            // to offset zero. Safe area padding also shortens the scroll indicator's track, which
            // the indicators' margin gives back.
            .safeAreaPadding(.bottom, expansion.overhang)
            .contentMargins(.bottom, -expansion.overhang, for: .scrollIndicators)
            .simultaneousTapGesture(in: .named(LocationCardExpansion.space)) { location in
                if !expansion.cardFrame.contains(location) { expansion.isOpen = false }
            }
    }
}
