#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct SettingsSearchScreenTests {
    private typealias Screen = SettingsScreen

    private static func flashing(in host: UIViewController) -> [NSObject] {
        Screen.elements(in: host).filter { ($0 as? UIAccessibilityIdentification)?.accessibilityIdentifier == "settings-search-flash" }
    }

    private static func isOnScreen(_ element: NSObject, in window: UIWindow) -> Bool {
        let frame = element.accessibilityFrame
        return window.screen.bounds.intersection(window.frame).contains(CGPoint(x: frame.midX, y: frame.midY))
    }

    @Test("a result on a screen a root row opens opens that screen, scrolls a long one to the item and flashes it")
    func aNestedResultOpensScrollsAndFlashes() async throws {
        try await withAccessibilityAutomation {
            let state = Screen.closed
            let data = String(localized: "settings_storage_browser_data")
            let result = try #require(SettingsSearch.results(for: data, in: state).first { $0.route == [.storage] })
            let list = SettingsList(sheets: SettingsSheetState(), query: data)
            let (window, host) = try Screen.show(list, state: state, height: 480)
            defer { window.isHidden = true }
            try await waitUntil { Screen.link(labeled: result.text, in: host) != nil }

            _ = try #require(Screen.link(labeled: result.text, in: host)).accessibilityActivate()

            try await waitUntil {
                Self.flashing(in: host).contains { $0.accessibilityLabel == data && Self.isOnScreen($0, in: window) }
            }
            #expect(Screen.depth(in: host) == 2)
            #expect(Screen.navigation(in: host)?.topViewController?.navigationItem.title == SettingsRow.storage.label)
        }
    }

    @Test("a result for a page's row opens the page and flashes that row, not the root's row of the same name")
    func aPageResultFlashesItsOwnRow() async throws {
        try await withAccessibilityAutomation {
            let state = Screen.closed
            let result = try #require(SettingsSearch.results(for: SettingsRow.storage.label, in: state)
                .first { $0.mark == .row(.moodleStorage) })
            let list = SettingsList(sheets: SettingsSheetState(), query: SettingsRow.storage.label)
            let (window, host) = try Screen.show(list, state: state, height: 874)
            defer { window.isHidden = true }
            try await waitUntil { Screen.link(labeled: result.text, in: host) != nil }

            _ = try #require(Screen.link(labeled: result.text, in: host)).accessibilityActivate()

            try await waitUntil { Self.flashing(in: host).contains { $0.accessibilityLabel == SettingsRow.storage.label } }
            #expect(Screen.depth(in: host) == 2)
            #expect(Screen.navigation(in: host)?.topViewController?.navigationItem.title
                == String(localized: PageSettings.moodle.titleKey))
        }
    }

    @Test("a result on the root closes the search, shows its row in place and flashes it")
    func aRootResultFlashesInPlace() async throws {
        try await withAccessibilityAutomation {
            let state = Screen.closed
            let result = try #require(SettingsSearch.results(for: SettingsRow.apiEndpoint.label, in: state)
                .first { $0.mark == .row(.apiEndpoint) })
            let list = SettingsList(sheets: SettingsSheetState(), query: SettingsRow.apiEndpoint.label)
            let (window, host) = try Screen.show(list, state: state, height: 874)
            defer { window.isHidden = true }
            try await waitUntil { Screen.link(labeled: result.text, in: host) != nil }

            _ = try #require(Screen.link(labeled: result.text, in: host)).accessibilityActivate()

            try await waitUntil {
                Self.flashing(in: host).contains { $0.accessibilityLabel == SettingsRow.apiEndpoint.label && Self.isOnScreen($0, in: window) }
            }
            #expect(Screen.depth(in: host) == 1)
        }
    }

    @Test("a screen on a result's way opens the next one, and only the last flashes its item")
    func eachScreenOpensTheNext() async throws {
        try await withAccessibilityAutomation {
            let jump = SettingsJump()
            let data = String(localized: "settings_storage_browser_data")
            let section = String(localized: "settings_browser_in_app")
            jump.target = SettingsSearchResult(
                row: .storage, path: [], route: [.page(.moodle), .storage], mark: .item(data, section: section, on: .storage)
            )
            let page = SettingsDestination.page(.moodle).view.environment(jump)
            let (window, host) = try Screen.show(page, state: Screen.closed, height: 874)
            defer { window.isHidden = true }

            try await waitUntil { Self.flashing(in: host).contains { $0.accessibilityLabel == data } }
            #expect(Screen.depth(in: host) == 2)
            #expect(jump.target == nil)
        }
    }

    @Test("of two items with the same label on a screen, the one the result names flashes")
    func theNamedOfTwoSameLabelsFlashes() async throws {
        try await withAccessibilityAutomation {
            let jump = SettingsJump()
            let label = String(localized: "live_activity_status_class_preparing")
            let (first, second) = ("Scenarios", "Timing")
            let screen = List {
                Section(first) { Text(label).settingsItem(label, section: first) }
                Section(second) { Text(label).settingsItem(label, section: second) }
            }
            jump.target = SettingsSearchResult(
                row: .liveActivity, path: [], route: [.liveActivity], mark: .item(label, section: second, on: .liveActivity)
            )
            let (window, host) = try Screen.show(screen.settingsDestination(.liveActivity).environment(jump), state: Screen.closed)
            defer { window.isHidden = true }

            try await waitUntil { !Self.flashing(in: host).isEmpty }
            let labels = Screen.elements(in: host).filter { $0.accessibilityLabel == label }
            #expect(labels.count == 2)
            let lowest = try #require(labels.max { $0.accessibilityFrame.minY < $1.accessibilityFrame.minY })
            #expect(Self.flashing(in: host) == [lowest])
        }
    }

    static let listedScreens: [SettingsDestination] = [
        .notificationPermissions, .storage, .appIcon, .page(.mail), .page(.browser), .page(.moodle),
    ]

    @Test("every item listed for a screen is on that screen under its mark", arguments: listedScreens)
    func everyListedItemIsOnItsScreen(screen: SettingsDestination) async throws {
        try await withAccessibilityAutomation {
            let jump = SettingsJump()
            let state = Screen.allOpenButSchool(AppPreferences())
            let (window, host) = try Screen.show(screen.view.environment(jump), state: state)
            defer { window.isHidden = true }
            let items = screen.items(in: state)
            #expect(!items.isEmpty)
            for item in items {
                jump.flashing = item.mark(on: screen)
                try await waitUntil {
                    Self.flashing(in: host).contains { $0.accessibilityLabel?.contains(item.title) == true }
                }
                jump.flashing = nil
                try await waitUntil { Self.flashing(in: host).isEmpty }
            }
        }
    }
}
#endif
