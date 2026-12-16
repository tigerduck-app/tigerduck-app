import SwiftUI

extension View {
    /// The search of a page whose title is a `PageTitleBar`, shown on a pull past the top and
    /// folded on a scroll. `.searchable` cannot do this there: with no large title to fold under,
    /// the bar keeps the field on screen at rest.
    func pullToRevealSearch(isRevealed: Binding<Bool>, isActive: Bool) -> some View {
        modifier(PullToRevealSearch(isRevealed: isRevealed, isActive: isActive))
    }
}

private struct PullToRevealSearch: ViewModifier {
    @Binding var isRevealed: Bool
    let isActive: Bool

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControlEnabled
    @State private var zone = Zone.top

    private var isPinned: Bool { voiceOverEnabled || switchControlEnabled }

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Zone.self) { geometry in
                Zone(offset: geometry.contentOffset.y + geometry.contentInsets.top)
            } action: { _, zone in
                self.zone = zone
                if zone == .pulled, !isRevealed {
                    withAnimation(.snappy) { isRevealed = true }
                } else {
                    foldIfScrolled()
                }
            }
            .onChange(of: isActive) { foldIfScrolled() }
            .onChange(of: isPinned, initial: true) { _, pinned in
                if pinned { isRevealed = true }
            }
    }

    private func foldIfScrolled() {
        guard zone == .scrolled, isRevealed, !isActive, !isPinned else { return }
        withAnimation(.snappy) { isRevealed = false }
    }

    nonisolated enum Zone: Equatable {
        case pulled, top, scrolled

        private static let revealDistance: CGFloat = 32
        private static let foldDistance: CGFloat = 8

        init(offset: CGFloat) {
            if offset < -Self.revealDistance {
                self = .pulled
            } else if offset > Self.foldDistance {
                self = .scrolled
            } else {
                self = .top
            }
        }
    }
}
