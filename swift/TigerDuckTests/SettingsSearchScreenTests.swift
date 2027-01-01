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
        Screen.elements(in: host).filter { ($0 as AnyObject).accessibilityIdentifier == "settings-search-flash" }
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
                Self.flashing(in: host).contains { $0.accessibilityLabel?.contains(data) == true && Self.isOnScreen($0, in: window) }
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

    @Test("a result for an icon far down the App Icon page brings it on screen")
    func anIconResultScrollsToItsTile() async throws {
        try await withAccessibilityAutomation {
            let jump = SettingsJump()
            let last = String(localized: try #require(AppIcon.allCases.last).titleKey)
            jump.target = SettingsSearchResult(
                row: .appIcon, path: [], route: [.appIcon], mark: .item(last, section: nil, on: .appIcon)
            )
            let page = AppIconSettingsView(host: FakeAlternateIconHost()).settingsDestination(.appIcon).environment(jump)
            let (window, host) = try Screen.show(page, state: Screen.closed, height: 874)
            defer { window.isHidden = true }

            try await waitUntil {
                Self.flashing(in: host).contains { $0.accessibilityLabel == last && Self.isOnScreen($0, in: window) }
            }
        }
    }

    static let listedScreens: [SettingsDestination] = [
        .notificationPermissions, .storage, .appIcon, .page(.mail), .page(.browser), .page(.moodle),
    ]

    @Test("every item listed for a screen is on that screen under its mark", arguments: listedScreens)
    func everyListedItemIsOnItsScreen(screen: SettingsDestination) async throws {
        try await withAccessibilityAutomation {
            try await Self.expectEveryItem(of: screen, on: screen.view, in: Screen.allOpenButSchool(AppPreferences()))
        }
    }

    @Test("every item listed for mail notifications, quiet hours on, is on that screen under its mark")
    func everyMailNotificationItemIsOnItsScreen() async throws {
        try await withAccessibilityAutomation {
            let h = MailAccountManagerTests.harness()
            await h.manager.login(studentID: "B10000000", password: "pw")
            MailNotificationSettingsView.muteBinding(for: h.manager).wrappedValue.quietHours.isEnabled = true
            var state = Screen.allOpenButSchool(AppPreferences())
            state.isMailQuietHoursOn = true
            let screen = MailNotificationSettingsView(account: h.manager).settingsDestination(.mailNotifications)
            // A compact DatePicker takes no accessibility identifier; the source check covers these two.
            let pickers: Set = [
                String(localized: "school_mail_quiet_hours_start"), String(localized: "school_mail_quiet_hours_end"),
            ]
            try await Self.expectEveryItem(of: .mailNotifications, on: screen, in: state, besides: pickers)
        }
    }

    private static func expectEveryItem(
        of screen: SettingsDestination, on view: some View, in state: SettingsState, besides pickers: Set<String> = []
    ) async throws {
        let jump = SettingsJump()
        let (window, host) = try Screen.show(view.environment(jump), state: state)
        defer { window.isHidden = true }
        let items = screen.items(in: state)
        #expect(!items.isEmpty)
        for item in items where !pickers.contains(item.title) {
            jump.flashing = item.mark(on: screen)
            try await waitUntil {
                flashing(in: host).contains { $0.accessibilityLabel?.contains(item.title) == true }
            }
            jump.flashing = nil
            try await waitUntil { flashing(in: host).isEmpty }
        }
    }

    @Test("each page's link on the Settings root is under the section its results start with")
    func eachPageLinkIsUnderItsSection() async throws {
        try await withAccessibilityAutomation {
            let preferences = AppPreferences()
            let state = Screen.allOpenButSchool(preferences)
            let list = SettingsList(sheets: SettingsSheetState())
            let (window, host) = try Screen.show(list, state: state, preferences: preferences)
            defer { window.isHidden = true }
            let pages = PageSettings.allCases.filter { $0.isShown(in: state) }
            try await waitUntil { pages.allSatisfy { Screen.link(labeled: String(localized: $0.titleKey), in: host) != nil } }
            let elements = Screen.elements(in: host)
            let headers = elements.filter { $0.accessibilityTraits.contains(.header) }
            for page in pages {
                let title = String(localized: page.titleKey)
                let link = try #require(Screen.link(labeled: title, in: host))
                // Tops, not the header's bottom: a list header can reach a third of a point into the row under it.
                let header = headers.filter { $0.accessibilityFrame.minY < link.accessibilityFrame.minY }
                    .max { $0.accessibilityFrame.minY < $1.accessibilityFrame.minY }
                #expect(header?.accessibilityLabel == String(localized: page.section.titleKey), "\(page)")
            }
        }
    }

    @Test("a result that opens a screen has a link's traits")
    func aResultReadsAsALink() async throws {
        try await withAccessibilityAutomation {
            let (linkWindow, linkHost) = try Screen.show(List { NavigationLink("Link") { Text(verbatim: "Next") } }, state: Screen.closed)
            defer { linkWindow.isHidden = true }
            try await waitUntil { Screen.link(labeled: "Link", in: linkHost) != nil }
            let traits = try #require(Screen.link(labeled: "Link", in: linkHost)).accessibilityTraits

            let query = SettingsRow.storage.label
            let results = SettingsSearch.results(for: query, in: Screen.closed).filter { !$0.route.isEmpty }
            #expect(!results.isEmpty)
            let (window, host) = try Screen.show(SettingsList(sheets: SettingsSheetState(), query: query), state: Screen.closed)
            defer { window.isHidden = true }
            try await waitUntil { results.allSatisfy { Screen.link(labeled: $0.text, in: host) != nil } }
            for result in results {
                #expect(Screen.link(labeled: result.text, in: host)?.accessibilityTraits == traits, "\(result.text)")
            }
        }
    }

    @Test("a jump that stopped short ends when the Settings root shows, so opening its screen by hand flashes nothing")
    func aJumpCutShortEnds() async throws {
        try await withAccessibilityAutomation {
            let jump = SettingsJump()
            let data = String(localized: "settings_storage_browser_data")
            jump.target = SettingsSearchResult(
                row: .storage, path: [], route: [.storage],
                mark: .item(data, section: String(localized: "settings_browser_in_app"), on: .storage)
            )
            let (window, host) = try Screen.show(SettingsList(sheets: SettingsSheetState(), jump: jump), state: Screen.closed)
            defer { window.isHidden = true }
            try await waitUntil { jump.target == nil }

            try await waitUntil { Screen.element(of: .storage, hint: nil, in: host) != nil }
            _ = try #require(Screen.element(of: .storage, hint: nil, in: host)).accessibilityActivate()
            try await waitUntil { Screen.depth(in: host) == 2 && Screen.shows(data, in: host) }
            #expect(jump.flashing == nil)
            #expect(Self.flashing(in: host).isEmpty)
        }
    }

    @Test("a screen left during its flash and opened again by hand flashes nothing and stays at its top")
    func aScreenLeftDuringItsFlashForgetsIt() async throws {
        try await withAccessibilityAutomation {
            let jump = SettingsJump()
            let cache = StorageKind.mailCache.title
            let item = try #require(SettingsDestination.storage.items(in: Screen.closed).first { $0.title == cache })
            let root = List {
                NavigationLink(SettingsRow.storage.label) { SettingsDestination.storage.view.environment(jump) }
            }
            let (window, host) = try Screen.show(root, state: Screen.closed, height: 600)
            defer { window.isHidden = true }
            @MainActor func storageList() -> UICollectionView? {
                guard let stack = Screen.navigation(in: host)?.viewControllers, stack.count == 2,
                      stack[0].viewIfLoaded?.window == nil else { return nil }
                return stack[1].view.descendants(ofType: UICollectionView.self).first
            }
            @MainActor func isAtTop(_ list: UICollectionView) -> Bool {
                list.contentOffset.y <= -list.adjustedContentInset.top + 0.5
            }
            @MainActor func openStorage() async throws {
                try await waitUntil { Screen.depth(in: host) == 1 && Screen.element(of: .storage, hint: nil, in: host) != nil }
                _ = try #require(Screen.element(of: .storage, hint: nil, in: host)).accessibilityActivate()
            }

            jump.target = SettingsSearchResult(row: .storage, path: [], route: [.storage], mark: item.mark(on: .storage))
            try await openStorage()
            try await waitUntil { !Self.flashing(in: host).isEmpty && storageList().map(isAtTop) == false }
            Screen.navigation(in: host)?.popViewController(animated: false)
            try await openStorage()

            try await waitUntil { storageList() != nil && Screen.shows(cache, in: host) }
            #expect(jump.flashing == nil)
            #expect(Self.flashing(in: host).isEmpty)
            #expect(storageList().map(isAtTop) == true)
        }
    }

    @Test("a page's storage header, last on a short screen, comes into view and flashes")
    func aStorageHeaderComesIntoView() async throws {
        try await withAccessibilityAutomation {
            let state = Screen.allOpenButSchool(AppPreferences())
            let result = try #require(SettingsSearch.results(for: SettingsRow.moodleStorage.label, in: state)
                .first { $0.mark == .row(.moodleStorage) })
            let jump = SettingsJump()
            jump.target = result
            let page = SettingsDestination.page(.moodle).view.environment(jump).environment(\.dynamicTypeSize, .accessibility5)
            let (window, host) = try Screen.show(page, state: state, height: 667)
            defer { window.isHidden = true }

            try await waitUntil { Self.flashing(in: host).contains { Self.isOnScreen($0, in: window) } }
            let list = try #require(host.view.descendants(ofType: UICollectionView.self).first)
            #expect(list.contentSize.height > list.bounds.height)
        }
    }
}
#endif
