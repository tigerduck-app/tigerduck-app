import SwiftUI

/// A menu at the top right of a page header, such as the ⋯ beside its `SyncStatusDot`.
///
/// Below iOS 26 it matches the Calendar "Today" button (40.33pt, a padded `.bordered`), so
/// header controls are one size across pages. On 26 Today's `.buttonStyle(.glass)` is 28.33pt, and glass
/// that short behind an icon reads as a sliver, so this is 36pt. The `.subheadline` glyph carries
/// the optical weight of Today's caption label. `HeaderControlMetricsTests` measures both against
/// the live Today button.
struct HeaderMenuButton<Items: View>: View {
    static var height: CGFloat {
        if #available(iOS 26, *) { 36 } else { 40 }
    }

    var symbol = "ellipsis"
    var accessibilityLabel = String(localized: "action_more_actions")
    var hasDot = false
    @ViewBuilder let items: () -> Items

    var body: some View {
        Menu(content: items) {
            HeaderGlyph(symbol: symbol, hasDot: hasDot)
        }
        .accessibilityLabel(Text(accessibilityLabel))
        .headerCircle()
    }
}

private struct HeaderGlyph: View {
    let symbol: String
    let hasDot: Bool

    var body: some View {
        Image(systemName: symbol)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.primary)
            .frame(minHeight: 20)
            .overlay(alignment: .topTrailing) {
                if hasDot { UnreadDot(size: 8, style: AnyShapeStyle(Color.badgeRed)).offset(x: 2, y: -2) }
            }
            .headerControlLabel()
    }
}

extension View {
    /// The glyph is smaller than its circle; without the shape only the glyph is tappable.
    func headerControlLabel() -> some View {
        let side = HeaderMenuButton<EmptyView>.height
        return frame(width: side, height: side).contentShape(.rect)
    }

    /// Sized outside the control: a menu closing back into its label resizes the label for a
    /// moment, and glass sized by the label squashes with it.
    @ViewBuilder
    func headerCircle(tint: Color? = nil, isInteractive: Bool = true) -> some View {
        let control = frame(width: HeaderMenuButton<EmptyView>.height, height: HeaderMenuButton<EmptyView>.height)
        if #available(iOS 26, *) {
            control.glassEffect(.regular.tint(tint).interactive(isInteractive), in: .circle)
        } else {
            // Below 26 no glass supplies a backing, and a bare glyph reads as unfinished beside
            // Today's filled pill. `.secondarySystemFill` is what `.bordered` fills with.
            control.background(Circle().fill(tint ?? Color(uiColor: .secondarySystemFill)))
        }
    }
}

struct HeaderIconButton: View {
    let symbol: String
    let labelKey: LocalizedStringResource
    /// A red dot for what the student has not seen.
    var hasDot = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HeaderGlyph(symbol: symbol, hasDot: hasDot)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text(labelKey))
        .headerCircle()
    }
}
