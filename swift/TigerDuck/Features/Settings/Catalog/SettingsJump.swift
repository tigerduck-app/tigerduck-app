import SwiftUI

/// A search result being opened: the screens on its way open one after another
/// (`settingsDestination`), and on the last one the marked row comes into view and flashes.
@Observable
final class SettingsJump {
    static let peakOpacity = 0.24
    static let pulses = 2
    static let pulseHalf: Duration = .milliseconds(250)
    /// A list rebuilds a row it scrolls to, which cancels the row's pulses and starts them again; a
    /// flash whose row does not come back within this ends.
    static let rebuildWait = pulseHalf * pulses * 2

    var target: SettingsSearchResult?
    var flashing: SettingsMark?
    @ObservationIgnored private var ending: (mark: SettingsMark, task: Task<Void, Never>)?

    func flash(_ mark: SettingsMark, scrolling proxy: ScrollViewProxy) {
        flashing = mark
        // A screen that has just appeared lays its rows out after this, and a lazy list can only
        // scroll to a row it has laid out.
        DispatchQueue.main.async { proxy.scrollTo(mark, anchor: .center) }
    }

    func pulsing(_ mark: SettingsMark) {
        guard ending?.mark == mark else { return }
        ending?.task.cancel()
        ending = nil
    }

    func stopped(_ mark: SettingsMark) {
        guard flashing == mark else { return }
        ending?.task.cancel()
        ending = (mark, Task { [weak self] in
            do { try await AppClock.sleep(until: .now + Self.rebuildWait) } catch { return }
            self?.flashed(mark)
        })
    }

    func flashed(_ mark: SettingsMark) {
        guard flashing == mark else { return }
        flashing = nil
        ending?.task.cancel()
        ending = nil
    }

    func left(_ screen: SettingsDestination?) {
        if let flashing, flashing.screen == screen { flashed(flashing) }
    }

    static func pulseAnimation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeInOut(duration: pulseHalf / .seconds(1))
    }

    static func glow(at step: Int, reduceMotion: Bool) -> Double {
        reduceMotion || step.isMultiple(of: 2) ? peakOpacity : 0
    }
}

extension EnvironmentValues {
    @Entry var settingsDestination: SettingsDestination?
    @Entry var settingsScroll: ScrollViewProxy?
}

extension View {
    func settingsMark(_ mark: SettingsMark, tile: Bool = false) -> some View {
        modifier(SettingsFlash(mark: mark, isTile: tile))
    }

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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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

    private func flash() async {
        jump?.pulsing(mark)
        // A row that comes later than its screen, as TigerSync's status, missed the screen's scroll.
        scroll?.scrollTo(mark, anchor: .center)
        for step in 0..<SettingsJump.pulses * 2 {
            withAnimation(SettingsJump.pulseAnimation(reduceMotion: reduceMotion)) {
                glow = SettingsJump.glow(at: step, reduceMotion: reduceMotion)
            }
            do {
                try await AppClock.sleep(until: .now + SettingsJump.pulseHalf)
            } catch {
                jump?.stopped(mark)
                return
            }
        }
        jump?.flashed(mark)
    }
}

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
