import SwiftUI

/// A search result being opened: the screens on its way open one after another
/// (`settingsDestination`), and on the last one the marked row comes into view and flashes.
@Observable
final class SettingsJump {
    var target: SettingsSearchResult?
    var flashing: SettingsMark?

    func flash(_ mark: SettingsMark, scrolling proxy: ScrollViewProxy) {
        flashing = mark
        proxy.scrollTo(mark, anchor: .center)
    }

    func flashed(_ mark: SettingsMark) {
        if flashing == mark { flashing = nil }
    }
}

extension EnvironmentValues {
    @Entry var settingsDestination: SettingsDestination?
    @Entry var settingsScroll: ScrollViewProxy?
}

extension View {
    /// Marks the row a search result for `mark` scrolls to and flashes. A tile, as an icon in a
    /// grid, flashes over itself; a list row flashes its whole row.
    func settingsMark(_ mark: SettingsMark, tile: Bool = false) -> some View {
        modifier(SettingsFlash(mark: mark, isTile: tile))
    }

    /// Marks an item of `SettingsDestination.items(in:)` on its screen.
    func settingsItem(_ title: String, section: String? = nil, tile: Bool = false) -> some View {
        modifier(SettingsItemMark(title: title, section: section, isTile: tile))
    }
}

private struct SettingsItemMark: ViewModifier {
    let title: String
    let section: String?
    let isTile: Bool
    @Environment(\.settingsDestination) private var destination

    func body(content: Content) -> some View {
        content.settingsMark(.item(title, section: section, on: destination), tile: isTile)
    }
}

private struct SettingsFlash: ViewModifier {
    /// Read by tests; VoiceOver does not speak an identifier.
    static let identifier = "settings-search-flash"

    let mark: SettingsMark
    let isTile: Bool
    @Environment(SettingsJump.self) private var jump: SettingsJump?
    @Environment(\.settingsScroll) private var scroll

    func body(content: Content) -> some View {
        let isLit = jump?.flashing == mark
        content
            .id(mark)
            .listRowBackground(isLit && !isTile ? FlashFill(isRow: true) { jump?.flashed(mark) } : nil)
            .overlay {
                if isLit && isTile {
                    FlashFill(isRow: false) { jump?.flashed(mark) }
                        .padding(-TigerDuckTheme.Spacing.xs)
                        .clipShape(.rect(cornerRadius: TigerDuckTheme.CornerRadius.md))
                        .allowsHitTesting(false)
                }
            }
            .accessibilityIdentifier(isLit ? Self.identifier : "")
            // A row that comes later than its screen, as TigerSync's status, missed the screen's scroll.
            .task(id: isLit) { if isLit { scroll?.scrollTo(mark, anchor: .center) } }
    }
}

/// Two pulses of the tint at a low alpha, about a second in all, over a list row's own background.
private struct FlashFill: View {
    static let peakOpacity = 0.24
    static let pulseHalf = 0.25

    let isRow: Bool
    let done: () -> Void
    @State private var isLit = false

    var body: some View {
        ZStack {
            if isRow { Self.rowBackground }
            Rectangle().fill(.tint).opacity(isLit ? Self.peakOpacity : 0)
        }
        .onAppear { pulse(0) }
    }

    private func pulse(_ step: Int) {
        guard step < 4 else { return done() }
        withAnimation(.easeInOut(duration: Self.pulseHalf)) {
            isLit = step.isMultiple(of: 2)
        } completion: {
            pulse(step + 1)
        }
    }

    private static var rowBackground: Color {
        #if os(iOS)
        Color(uiColor: .secondarySystemGroupedBackground)
        #else
        Color(nsColor: .controlBackgroundColor)
        #endif
    }
}
