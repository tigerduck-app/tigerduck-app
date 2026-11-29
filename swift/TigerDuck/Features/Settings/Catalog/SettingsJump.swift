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

    /// Ends a flash on `screen`, nil for the Settings root, that its screen closed before it ended.
    func left(_ screen: SettingsDestination?) {
        if let flashing, flashing.screen == screen { self.flashing = nil }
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
    static let peakOpacity = 0.24
    static let pulseHalf: Duration = .milliseconds(250)

    let mark: SettingsMark
    let isTile: Bool
    @Environment(SettingsJump.self) private var jump: SettingsJump?
    @Environment(\.settingsScroll) private var scroll
    @State private var glow = 0.0

    func body(content: Content) -> some View {
        let isLit = jump?.flashing == mark
        content
            .id(mark)
            .listRowBackground(isLit && !isTile ? FlashFill(glow: glow, isRow: true) : nil)
            .overlay {
                if isLit && isTile {
                    FlashFill(glow: glow, isRow: false)
                        .padding(-TigerDuckTheme.Spacing.xs)
                        .clipShape(.rect(cornerRadius: TigerDuckTheme.CornerRadius.md))
                        .allowsHitTesting(false)
                }
            }
            .accessibilityIdentifier(isLit ? Self.identifier : "")
            .task(id: isLit) { if isLit { await flash() } }
    }

    /// Two pulses, about a second in all.
    private func flash() async {
        // A row that comes later than its screen, as TigerSync's status, missed the screen's scroll.
        scroll?.scrollTo(mark, anchor: .center)
        for step in 0..<4 {
            withAnimation(.easeInOut(duration: Self.pulseHalf / .seconds(1))) {
                glow = step.isMultiple(of: 2) ? Self.peakOpacity : 0
            }
            do { try await AppClock.sleep(until: .now + Self.pulseHalf) } catch { return }
        }
        jump?.flashed(mark)
    }
}

/// The tint at `glow` over a list row's own background.
private struct FlashFill: View {
    let glow: Double
    let isRow: Bool

    var body: some View {
        ZStack {
            if isRow { Self.rowBackground }
            Rectangle().fill(.tint).opacity(glow)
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
