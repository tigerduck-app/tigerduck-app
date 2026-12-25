#if os(iOS)
import SwiftUI
import Testing
import TigerDuckCore
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct AccentGradientScreenTests {
    private typealias Screen = SettingsScreen

    struct Look: CustomTestStringConvertible {
        let name: String
        let style: UIUserInterfaceStyle
        let size: UIContentSizeCategory?

        var testDescription: String { name }
        var height: CGFloat { size == nil ? 812 : 2600 }

        static let all = [
            Look(name: "light", style: .light, size: nil),
            Look(name: "dark", style: .dark, size: nil),
            Look(name: "light-largest", style: .light, size: .accessibilityExtraExtraExtraLarge),
            Look(name: "dark-largest", style: .dark, size: .accessibilityExtraExtraExtraLarge),
        ]
    }

    enum Editing: String, CaseIterable, CustomTestStringConvertible {
        case oneStop, linear, radial, angular, mesh

        var testDescription: String { rawValue }

        var accent: AccentGradient {
            guard let style = AccentGradient.Style(rawValue: rawValue) else { return AccentGradient(color: 0x4B48D1) }
            return AccentGradient(stops: [0x4B48D1, 0x9442C7, 0xD61F45], style: style)!
        }
    }

    private static let keys = ["accentColorHex", "accentGradient"]

    private static func withAccent(_ accent: AccentGradient, _ body: (AppPreferences) async throws -> Void) async throws {
        try await withExclusiveRealDefaults {
            let saved = keys.map { UserDefaults.standard.object(forKey: $0) }
            defer {
                for (key, value) in zip(keys, saved) {
                    if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
                }
            }
            let preferences = AppPreferences()
            preferences.accent = accent
            try await body(preferences)
        }
    }

    private static func window(_ view: some View, look: Look) throws -> (UIWindow, UIViewController) {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 375, height: look.height)
        window.overrideUserInterfaceStyle = look.style
        let host = UIHostingController(rootView: view)
        window.rootViewController = host
        if let size = look.size { window.traitOverrides.preferredContentSizeCategory = size }
        window.isHidden = false
        return (window, host)
    }

    private static func save(_ window: UIWindow, as name: String, look: Look) {
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        window.saveSnapshot(as: "accent-\(name)-\(look.name)-\(language)")
    }

    private static func label(_ key: LocalizedStringResource) -> String {
        String(localized: key)
    }

    @Test("the accent row with a gradient saved, its gradient usage link beside it", arguments: Look.all)
    func settingsRow(look: Look) async throws {
        try await withAccessibilityAutomation {
            try await Self.withAccent(Editing.linear.accent) { preferences in
                let view = SettingsList(sheets: SettingsSheetState())
                let (window, host) = try Screen.show(
                    view.tint(preferences.accentTint), state: Screen.allOpenButSchool(preferences),
                    preferences: preferences, width: 375, height: look.height, style: look.style
                )
                defer { window.isHidden = true }
                if let size = look.size { window.traitOverrides.preferredContentSizeCategory = size }
                let usage = String(localized: PageSettings.accentGradient.titleKey)
                try await waitUntil { Screen.link(labeled: usage, in: host) != nil }
                #expect(Screen.link(labeled: usage, in: host)?.accessibilityTraits.contains(.notEnabled) == false)
                let custom = try #require(accessibilityElement(labeled: Self.label("settings_accent_gradient_custom"), in: host.view))
                #expect(custom.accessibilityTraits.contains(.selected))
                let blue = try #require(accessibilityElement(labeled: Self.label("color_name_blue"), in: host.view))
                #expect(!blue.accessibilityTraits.contains(.selected))
                Self.save(window, as: "settings", look: look)
            }
        }
    }

    @Test("the gradient switches and the link to them are dimmed while the accent is one colour",
          arguments: [Editing.oneStop, .linear])
    func switchesNeedAGradient(editing: Editing) async throws {
        try await withAccessibilityAutomation {
            try await Self.withAccent(editing.accent) { preferences in
                let state = Screen.allOpenButSchool(preferences)
                let (root, rootHost) = try Screen.show(
                    SettingsList(sheets: SettingsSheetState()), state: state,
                    preferences: preferences, width: 375, height: 812, style: .light
                )
                defer { root.isHidden = true }
                let usage = String(localized: PageSettings.accentGradient.titleKey)
                try await waitUntil { Screen.link(labeled: usage, in: rootHost) != nil }
                let link = try #require(Screen.link(labeled: usage, in: rootHost))
                #expect(link.accessibilityTraits.contains(.notEnabled) == !editing.accent.isGradient)
                root.isHidden = true

                let (window, host) = try Screen.show(
                    PageSettings.accentGradient.view, state: state,
                    preferences: preferences, width: 375, height: 812, style: .light
                )
                defer { window.isHidden = true }
                let switches = [SettingsRow.accentGradientOnWidgets, .accentGradientOnWatch, .accentGradientOnLiveActivities]
                try await waitUntil { switches.allSatisfy { Screen.shows($0.label, in: host) } }
                for row in switches {
                    let toggle = try #require(accessibilityElement(labeled: row.label, in: host.view))
                    #expect(toggle.accessibilityTraits.contains(.notEnabled) == !editing.accent.isGradient, "\(row)")
                }
                Self.save(window, as: "switches-\(editing.rawValue)", look: Look.all[0])
            }
        }
    }

    @Test("the editor shows the style and direction only for a gradient", arguments: Editing.allCases, Look.all)
    func editor(editing: Editing, look: Look) async throws {
        try await withAccessibilityAutomation {
            try await Self.withAccent(editing.accent) { preferences in
                let (window, host) = try Self.window(AccentGradientEditor(preferences: preferences).tint(preferences.accentTint), look: look)
                defer { window.isHidden = true }
                let accent = editing.accent
                let add = Self.label("action_add")
                try await waitUntil { Screen.elements(in: host).contains { $0.accessibilityLabel == add } }
                let elements = Screen.elements(in: host)
                let labels = elements.compactMap(\.accessibilityLabel)
                @MainActor func button(_ key: LocalizedStringResource) -> NSObject? {
                    elements.first { $0.accessibilityLabel == Self.label(key) }
                }

                for (index, stop) in accent.stops.enumerated() {
                    let name = String(format: Self.label("a11y_accent_gradient_stop"), index + 1)
                    let hex = String(format: "#%06lX", stop)
                    let well = try #require(elements.first { $0 is UIColorWell && $0.accessibilityValue == hex }, "\(labels)")
                    #expect(well.accessibilityTraits.contains(.button))
                    #expect(well.accessibilityFrame.contains(well.accessibilityActivationPoint))
                    #expect(!labels.contains(hex))
                    let remove = [Self.label("action_remove"), name].joined(separator: ", ")
                    #expect(labels.contains(remove) == accent.isGradient)
                }
                let reorderControls = elements.filter { String(describing: type(of: $0)).contains("ReorderControl") }
                #expect(reorderControls.count == accent.stops.count, "\(labels)")
                for style in AccentGradient.Style.allCases {
                    #expect((button(style.titleKey) != nil) == accent.isGradient, "\(style)")
                    #expect((button(style.titleKey)?.accessibilityTraits.contains(.selected) ?? false) == (accent.isGradient && style == accent.style))
                }
                for direction in AccentGradient.Direction.allCases {
                    #expect((button(direction.titleKey) != nil) == (accent.isGradient && accent.style == .linear), "\(direction)")
                }
                Self.save(window, as: "editor-\(editing.rawValue)", look: look)
            }
        }
    }

    @Test("a change made right before the editor closes is saved")
    func editorSavesOnClosing() async throws {
        try await withAccessibilityAutomation {
            try await Self.withAccent(Editing.linear.accent) { preferences in
                let (window, host) = try Self.window(AccentGradientEditor(preferences: preferences), look: Look.all[0])
                defer { window.isHidden = true }
                let radial = Self.label(AccentGradient.Style.radial.titleKey)
                try await waitUntil { Screen.elements(in: host).contains { $0.accessibilityLabel == radial } }

                _ = try #require(Screen.elements(in: host).first { $0.accessibilityLabel == radial }).accessibilityActivate()
                #expect(preferences.accent == Editing.linear.accent)
                window.rootViewController = nil
                try await waitUntil { preferences.accent == Editing.radial.accent }
            }
        }
    }

    @Test("a change in the editor applies at once, and closing it unchanged keeps an accent set meanwhile")
    func editorAppliesAtOnce() async throws {
        try await withAccessibilityAutomation {
            try await Self.withAccent(Editing.linear.accent) { preferences in
                let (window, host) = try Self.window(AccentGradientEditor(preferences: preferences), look: Look.all[0])
                defer { window.isHidden = true }
                let radial = Self.label(AccentGradient.Style.radial.titleKey)
                try await waitUntil { Screen.elements(in: host).contains { $0.accessibilityLabel == radial } }

                _ = try #require(Screen.elements(in: host).first { $0.accessibilityLabel == radial }).accessibilityActivate()
                try await waitUntil { preferences.accent == Editing.radial.accent }

                preferences.accent = Editing.oneStop.accent
                window.rootViewController = nil
                try await Task.sleep(for: .milliseconds(500))
                #expect(preferences.accent == Editing.oneStop.accent)
            }
        }
    }

    @Test("More draws its feature icons in the gradient", arguments: Look.all)
    func more(look: Look) async throws {
        try await withAccessibilityAutomation {
            try await Self.withAccent(Editing.linear.accent) { preferences in
                let window = try MoreScreen.window(
                    width: 375, height: 812, style: look.style, textSize: look.size, tint: preferences.accentTint,
                    settings: EmptyView(), feature: EmptyView()
                )
                window.makeKeyAndVisible()
                defer { window.isHidden = true }
                try await waitUntil { MoreScreen.gear(in: window) != nil }
                Self.save(window, as: "more", look: look)
            }
        }
    }
}
#endif
