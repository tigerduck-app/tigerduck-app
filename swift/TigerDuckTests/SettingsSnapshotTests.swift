#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct SettingsSnapshotTests {
    private typealias Screen = SettingsScreen
    static let proPhoneWidth: CGFloat = 402
    static let narrowestPhoneWidth: CGFloat = 375
    static let widths = [proPhoneWidth, narrowestPhoneWidth]

    private static func state(_ preferences: AppPreferences) -> SettingsState {
        var state = Screen.allOpenButSchool(preferences)
        state.isChineseUI = Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true
        return state
    }

    @Test("the Settings root", arguments: widths)
    func root(width: CGFloat) async throws {
        try await withAccessibilityAutomation {
            let preferences = AppPreferences()
            let (window, host) = try Screen.show(
                SettingsList(sheets: SettingsSheetState()), state: Self.state(preferences),
                preferences: preferences, width: width, height: 874
            )
            defer { window.isHidden = true }
            try await waitUntil { Screen.shows(SettingsRow.accentColor.label, in: host) }
            try await Self.saveEveryScreen(of: window, as: "root-\(Int(width))")
        }
    }

    @Test("each page's settings", arguments: PageSettings.allCases, widths)
    func page(page: PageSettings, width: CGFloat) async throws {
        try await withAccessibilityAutomation {
            let preferences = AppPreferences()
            let state = Self.state(preferences)
            let (window, host) = try Screen.show(page.view, state: state, preferences: preferences, width: width, height: 874)
            defer { window.isHidden = true }
            let first = try #require(page.rows.first { $0.isShown(in: state) })
            try await waitUntil { Screen.shows(first.label, in: host) }
            try await Self.saveEveryScreen(of: window, as: "page-\(page)-\(Int(width))")
        }
    }

    @Test("the Library page, whose flip switch has a two-line footer", arguments: ClubScreensTests.looks, widths)
    func libraryFooter(look: ClubScreensTests.Look, width: CGFloat) async throws {
        try await withAccessibilityAutomation {
            let preferences = AppPreferences()
            let (window, host) = try Screen.show(
                PageSettings.library.view, state: Self.state(preferences), preferences: preferences,
                width: width, height: 874, style: look.style
            )
            defer { window.isHidden = true }
            window.traitOverrides.preferredContentSizeCategory = look.textSize
            let note = String(localized: "settings_flip_to_library_closed_note")
            try await waitUntil { Screen.shows(note, in: host) }
            try await Self.saveEveryScreen(of: window, as: "library-\(look.testDescription)-\(Int(width))")
        }
    }

    @Test("a search with results", arguments: widths)
    func search(width: CGFloat) async throws {
        try await withAccessibilityAutomation {
            let preferences = AppPreferences()
            let state = Self.state(preferences)
            let query = String(localized: "settings_section_notifications")
            let results = SettingsSearch.results(for: query, in: state)
            #expect(!results.isEmpty)
            let list = SettingsList(sheets: SettingsSheetState(), query: query)
            let (window, host) = try Screen.show(list, state: state, preferences: preferences, width: width, height: 874)
            defer { window.isHidden = true }
            try await waitUntil { results.allSatisfy { Screen.shows($0.text, in: host) } }
            try await Self.saveEveryScreen(of: window, as: "search-\(Int(width))")
        }
    }

    @Test("the toast a closed gate shows", arguments: widths)
    func toast(width: CGFloat) async throws {
        try await withAccessibilityAutomation {
            let gate = SettingsGate.tigerSync
            let page = ZStack { PageSettings.home.view; Screen.ShowsToast(message: gate.reasonKey) }
            let (window, host) = try Screen.show(page.toastHost(), state: Screen.closed, width: width, height: 874)
            defer { window.isHidden = true }
            let reason = String(localized: gate.reasonKey)
            try await waitUntil { accessibilityElement(labeled: reason, in: host.view) != nil }
            try await Task.sleep(for: .milliseconds(400))
            Self.save(window, as: "toast-\(Int(width))")
        }
    }

    static let nestedQueries: [LocalizedStringResource] = [
        "settings_storage_browser_data", "live_activity_status_class_preparing", "school_mail_quiet_hours",
        "sync_content_class_table_all",
    ]

    @Test("searches that reach the items of the screens Settings opens", arguments: nestedQueries.indices)
    func nestedSearch(index: Int) async throws {
        try await withAccessibilityAutomation {
            let preferences = AppPreferences()
            let state = Self.state(preferences)
            let query = String(localized: Self.nestedQueries[index])
            let results = SettingsSearch.results(for: query, in: state)
            #expect(results.contains { $0.route.count > $0.row.route.count })
            let list = SettingsList(sheets: SettingsSheetState(), query: query)
            let (window, host) = try Screen.show(list, state: state, preferences: preferences, width: Self.proPhoneWidth, height: 874)
            defer { window.isHidden = true }
            try await waitUntil { Screen.shows(results[0].text, in: host) }
            try await Self.saveEveryScreen(of: window, as: "search-nested-\(index)")
        }
    }

    @Test("the flash on an item a result opens", arguments: [SettingsDestination.storage, .page(.moodle)])
    func flash(on screen: SettingsDestination) async throws {
        try await withAccessibilityAutomation {
            let preferences = AppPreferences()
            let state = Self.state(preferences)
            let query = String(localized: "settings_downloaded_files_moodle")
            let result = try #require(SettingsSearch.results(for: query, in: state).first { $0.route == [screen] })
            let list = SettingsList(sheets: SettingsSheetState(), query: query)
            let (window, host) = try Screen.show(list, state: state, preferences: preferences, width: Self.proPhoneWidth, height: 874)
            defer { window.isHidden = true }
            try await waitUntil { Screen.link(labeled: result.text, in: host) != nil }
            _ = try #require(Screen.link(labeled: result.text, in: host)).accessibilityActivate()
            try await waitUntil { Screen.depth(in: host) == 2 }
            for frame in 0..<8 {
                Self.save(window, as: "flash-\(screen == .storage ? "storage" : "moodle")-\(frame)")
                try await Task.sleep(for: .milliseconds(120))
            }
        }
    }

    private static func saveEveryScreen(of window: UIWindow, as name: String) async throws {
        let list = try #require(window.rootViewController?.view.descendants(ofType: UICollectionView.self).first)
        for screen in 0..<6 {
            try await Task.sleep(for: .milliseconds(400))
            #expect(list.contentSize.width <= list.bounds.width + 0.5, "\(name) is wider than the phone")
            save(window, as: "\(name)-\(screen)")
            let end = list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.height
            let next = min(list.contentOffset.y + list.bounds.height * 0.8, end)
            guard next > list.contentOffset.y + 1 else { break }
            list.setContentOffset(CGPoint(x: 0, y: next), animated: false)
        }
    }

    private static func save(_ window: UIWindow, as name: String, file: String = #filePath) {
        let out = URL(filePath: file).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: ".out/settings-by-page")
        // CI's checkout has no `.out` folder, so only a local run keeps the picture.
        guard FileManager.default.fileExists(atPath: out.deletingLastPathComponent().path(percentEncoded: false)) else { return }
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        try? image.pngData()?.write(to: out.appending(path: "\(name)-\(language).png"))
    }
}
#endif
