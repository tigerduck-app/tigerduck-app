#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct SettingsScreenTests {
    private typealias Screen = SettingsScreen

    static let closedRows: [(SettingsRow, Bool)] = SettingsRow.allCases.filter { $0.gate != nil }.flatMap { row in
        guard case .page = row.place else { return [(row, true)] }
        return [(row, false), (row, true)]
    }

    @Test("a closed gate leaves its row a dimmed control with the reason as its hint, and changes nothing",
          arguments: closedRows)
    func aClosedGateShowsWhy(row: SettingsRow, fromSettings: Bool) async throws {
        try await withAccessibilityAutomation {
            let preferences = AppPreferences()
            let flip = preferences.flipToLibraryEnabled
            let view = fromSettings ? AnyView(SettingsList(sheets: SettingsSheetState())) : Screen.screen(of: row)
            let (window, host) = try Screen.show(view, state: Screen.closed, preferences: preferences)
            defer { window.isHidden = true }
            if fromSettings, case .page(let page) = row.place { try await Screen.open(page, from: host) }
            let reason = String(localized: try #require(row.closedReason(in: Screen.closed)))
            try await waitUntil { Screen.element(of: row, hint: reason, in: host) != nil }
            let depth = Screen.depth(in: host)
            let element = try #require(Screen.element(of: row, hint: reason, in: host))

            #expect(element.accessibilityTraits.contains(.notEnabled))
            switch row {
            case .flipToLibrary:
                #expect(element.accessibilityTraits.contains(.toggleButton))
                #expect(element.accessibilityValue != nil)
            case .mailDisplayName:
                #expect(element is UITextField)
            default:
                #expect(element.accessibilityTraits.contains(.button))
            }
            // Refused, so VoiceOver taps the activation point, which the row's tap catcher covers.
            #expect(!element.accessibilityActivate())
            #expect(element.accessibilityFrame.contains(element.accessibilityActivationPoint))

            try await Task.sleep(for: .milliseconds(300))
            #expect(Screen.depth(in: host) == depth)
            #expect(preferences.flipToLibraryEnabled == flip)
        }
    }

    @Test("a finger's tap on a closed row shows the reason and leaves the control as it was",
          arguments: [SettingsRow.flipToLibrary, .liveActivity])
    func aTapOnAClosedRowShowsWhy(row: SettingsRow) async throws {
        try await withAccessibilityAutomation {
            let preferences = AppPreferences()
            let flip = preferences.flipToLibraryEnabled
            let result = try #require(SettingsSearch.results(for: row.label, in: Screen.closed).first { $0.row == row })
            let onRoot = if case .section = row.place { true } else { false }
            let view = onRoot ? AnyView(SettingsList(sheets: SettingsSheetState(), query: row.label)) : Screen.screen(of: row)
            let (window, host) = try Screen.show(view, state: Screen.closed, preferences: preferences, height: 874)
            defer { window.isHidden = true }
            let reason = String(localized: try #require(row.closedReason(in: Screen.closed)))
            if onRoot {
                try await waitUntil { Screen.link(labeled: result.text, in: host) != nil }
                _ = try #require(Screen.link(labeled: result.text, in: host)).accessibilityActivate()
            }
            let reachable = window.screen.bounds.insetBy(dx: 0, dy: 120)
            try await waitUntil {
                Screen.element(of: row, hint: reason, in: host).map { reachable.contains($0.accessibilityActivationPoint) } == true
            }
            let element = try #require(Screen.element(of: row, hint: reason, in: host))
            let value = element.accessibilityValue
            let depth = Screen.depth(in: host)
            #expect(accessibilityElement(labeled: reason, in: host.view) == nil)

            let point = window.convert(element.accessibilityActivationPoint, from: window.screen.coordinateSpace)
            try await fingerTap(at: point, in: window)

            try await waitUntil { accessibilityElement(labeled: reason, in: host.view) != nil }
            #expect(Screen.element(of: row, hint: reason, in: host)?.accessibilityValue == value)
            #expect(preferences.flipToLibraryEnabled == flip)
            #expect(Screen.depth(in: host) == depth)
        }
    }

    @Test("a toast shows its message over the page and goes away")
    func aToastShowsAndGoesAway() async throws {
        try await withAccessibilityAutomation {
            let reason = String(localized: SettingsGate.tigerSync.reasonKey)
            let page = ZStack { PageSettings.home.view; Screen.ShowsToast(message: SettingsGate.tigerSync.reasonKey) }
            let (window, host) = try Screen.show(page.toastHost(), state: Screen.closed)
            defer { window.isHidden = true }

            try await waitUntil { accessibilityElement(labeled: reason, in: host.view) != nil }
            try await waitUntil(timeout: .seconds(10)) { accessibilityElement(labeled: reason, in: host.view) == nil }
        }
    }

    @Test("a row whose feature lacks its sync asks to turn it on, and opens nothing by itself", arguments: [SettingsRow.assignmentReminders, .liveActivity])
    func aRowAsksForItsSync(row: SettingsRow) async throws {
        try await withAccessibilityAutomation {
            let state = SettingsState(isAssignmentSyncOn: false, canTurnOnSync: true)
            let (window, host) = try Screen.show(SettingsList(sheets: SettingsSheetState()), state: state)
            defer { window.isHidden = true }
            try await waitUntil { Screen.element(of: row, hint: nil, in: host) != nil }
            let depth = Screen.depth(in: host)

            #expect(try #require(Screen.element(of: row, hint: nil, in: host)).accessibilityActivate())

            try await waitUntil { host.presentedViewController is UIAlertController }
            let alert = try #require(host.presentedViewController as? UIAlertController)
            #expect(alert.title == String(format: String(localized: "sync_on_title"), row.label))
            let tigerSync = String(localized: "sync_on_tigersync_too")
            let assignments = String(format: String(localized: "sync_on_syncs_one"), String(localized: "cloud_sync_assignments"))
            #expect(alert.message == (row == .liveActivity ? tigerSync : tigerSync + "\n" + assignments))
            #expect(Screen.depth(in: host) == depth)
            host.dismiss(animated: false)
        }
    }

    @Test("a gate that changes while its row is on screen disables or enables the row",
          arguments: [SettingsRow.assignmentReminders, .moodleNotifications, .mailNotifications, .flipToLibrary, .mailDisplayName])
    func aGateChangeReachesTheOpenPage(row: SettingsRow) async throws {
        try await withAccessibilityAutomation {
            let gate = try #require(row.gate)
            let open = SettingsState(
                school: .init(isSignedIn: true), library: .init(isSignedIn: true), mail: .init(isSignedIn: true),
                isCloudSyncOn: true, hasFlipToLibrary: true, hasSchoolMail: true
            )
            let live = Screen.LiveState(open)
            let (window, host) = try Screen.show(Screen.screen(of: row), live: live)
            defer { window.isHidden = true }
            let reason = String(localized: gate.reasonKey)
            @MainActor func hint() -> String? { Screen.element(of: row, hint: nil, in: host)?.accessibilityHint }
            try await waitUntil { Screen.element(of: row, hint: nil, in: host) != nil }
            #expect(hint() != reason)

            live.state = Self.closing(gate, in: open)
            try await waitUntil { hint() == reason }

            live.state = open
            try await waitUntil { Screen.element(of: row, hint: nil, in: host) != nil && hint() != reason }
        }
    }

    @Test("a page left with no row goes back")
    func anEmptyPageGoesBack() async throws {
        try await withAccessibilityAutomation {
            let live = Screen.LiveState(SettingsState(hasSchoolMail: true))
            let page = PageSettings.mail
            let root = List { NavigationLink(String(localized: page.titleKey)) { page.view } }
            let (window, host) = try Screen.show(root, live: live)
            defer { window.isHidden = true }
            try await Screen.open(page, from: host)
            try await waitUntil { Screen.shows(SettingsRow.mailDisplayName.label, in: host) }

            live.state.hasSchoolMail = false

            try await waitUntil { Screen.depth(in: host) == 1 }
        }
    }

    private static func closing(_ gate: SettingsGate, in state: SettingsState) -> SettingsState {
        var closed = state
        switch gate {
        case .tigerSync: closed.isCloudSyncOn = false
        case .schoolSignIn: closed.school.isSignedIn = false
        case .mailSignIn: closed.mail.isSignedIn = false
        case .librarySignIn: closed.library.isSignedIn = false
        }
        return closed
    }

    @Test("from Settings, a page reads the state Settings has")
    func aPageFromSettingsSeesAnOpenGate() async throws {
        try await withAccessibilityAutomation {
            let state = SettingsState(library: .init(isSignedIn: true), hasFlipToLibrary: true)
            let (window, host) = try Screen.show(SettingsList(sheets: SettingsSheetState()), state: state)
            defer { window.isHidden = true }
            try await Screen.open(.library, from: host)
            try await waitUntil { Screen.element(of: .flipToLibrary, hint: nil, in: host) != nil }

            let row = try #require(Screen.element(of: .flipToLibrary, hint: nil, in: host))
            #expect(!row.accessibilityTraits.contains(.notEnabled))
            #expect(row.accessibilityHint == nil)
        }
    }

    @Test("every row a page lists in this state is on that page", arguments: PageSettings.allCases)
    func everyRowOfAPageIsOnIt(page: PageSettings) async throws {
        try await withAccessibilityAutomation {
            let preferences = AppPreferences()
            let state = Screen.allOpenButSchool(preferences)
            let (window, host) = try Screen.show(page.view, state: state, preferences: preferences)
            defer { window.isHidden = true }
            let rows = page.rows.filter { $0.isShown(in: state) }
            try await waitUntil { rows.allSatisfy { Screen.shows($0.label, in: host) } }
        }
    }

    @Test("every row of the Settings root and every page is on it")
    func everyRootRowIsOnSettings() async throws {
        try await withAccessibilityAutomation {
            let state = Screen.allOpenButSchool(AppPreferences())
            let (window, host) = try Screen.show(SettingsList(sheets: SettingsSheetState()), state: state, height: 4000)
            defer { window.isHidden = true }
            let rows = SettingsRow.allCases.filter { row in
                if case .section = row.place { return row.isShown(in: state) }
                return false
            }
            let pages = PageSettings.allCases.map { String(localized: $0.titleKey) }
            try await waitUntil {
                rows.allSatisfy { Screen.shows($0.label, in: host) } && pages.allSatisfy { Screen.link(labeled: $0, in: host) != nil }
            }
        }
    }

    @Test("a row its condition hides is not on its page")
    func hiddenRowsAreNotOnTheirPage() async throws {
        try await withAccessibilityAutomation {
            var state = Screen.closed
            state.isChineseUI = true
            for (page, hidden, shown) in [(PageSettings.classTable, SettingsRow.englishCourseNames, SettingsRow.showClassroom),
                                          (.accentGradient, .accentGradientOnWatch, .accentGradientOnWidgets),
                                          (.moodle, .moodleOpenIn, .pinMyself)] {
                let (window, host) = try Screen.show(page.view, state: state)
                defer { window.isHidden = true }
                try await waitUntil { Screen.shows(shown.label, in: host) }
                #expect(!Screen.shows(hidden.label, in: host))
            }
        }
    }

    @Test("the flip switch's footer says what a flip does and, under it, that a flip while the library is closed does nothing")
    func theFlipFooterHasTheClosedNote() async throws {
        try await withAccessibilityAutomation {
            let state = Screen.allOpenButSchool(AppPreferences())
            let (window, host) = try Screen.show(PageSettings.library.view, state: state)
            defer { window.isHidden = true }
            let summary = String(localized: "settings_flip_to_library_summary")
            let note = String(localized: "settings_flip_to_library_closed_note")
            try await waitUntil { Screen.shows(SettingsRow.flipToLibrary.label, in: host) && Screen.shows(note, in: host) }

            #expect(Screen.shows(summary, in: host))
            let lines = Screen.elements(in: host)
            let summaryFrame = try #require(lines.first { $0.accessibilityLabel == summary }).accessibilityFrame
            let noteFrame = try #require(lines.first { $0.accessibilityLabel == note }).accessibilityFrame
            #expect(noteFrame.minY >= summaryFrame.maxY)
        }
    }

    @Test("signing out of school while bulletin notifications are open dims their enable button with the reason")
    func bulletinPushDimsWhenTheSchoolSignInEnds() async throws {
        try await withAccessibilityAutomation {
            var state = Screen.allOpenButSchool(AppPreferences())
            state.school.isSignedIn = true
            let live = Screen.LiveState(state)
            let opened = "bulletin rules"
            let (window, host) = try Screen.show(BulletinPushDestination { Text(opened) }, live: live)
            defer { window.isHidden = true }
            try await waitUntil { Screen.shows(opened, in: host) }

            live.state.school.isSignedIn = false

            let reason = String(localized: try #require(SettingsRow.bulletinPush.closedReason(in: live.state)))
            let enable = String(localized: "bulletin_push_enable_action")
            @MainActor func button() -> NSObject? {
                Screen.elements(in: host).first { $0.accessibilityLabel?.contains(enable) == true }
            }
            try await waitUntil { button()?.accessibilityHint == reason }
            #expect(try #require(button()).accessibilityTraits.contains(.notEnabled))
            #expect(!Screen.shows(opened, in: host))
        }
    }

    @Test("a search result opens the page that holds the row", arguments: PageSettings.allCases)
    func aResultOpensItsPage(page: PageSettings) async throws {
        try await withAccessibilityAutomation {
            let state = Screen.closed
            let row = try #require(page.rows.first { $0.isShown(in: state) })
            let result = try #require(SettingsSearch.results(for: row.label, in: state).first { $0.row == row })
            let list = SettingsList(sheets: SettingsSheetState(), query: row.label)
            let (window, host) = try Screen.show(list, state: state)
            defer { window.isHidden = true }
            try await waitUntil { Screen.link(labeled: result.text, in: host) != nil }

            _ = try #require(Screen.link(labeled: result.text, in: host)).accessibilityActivate()

            try await waitUntil { Screen.depth(in: host) == 2 }
            let title = Screen.navigation(in: host)?.topViewController?.navigationItem.title
            #expect(title == String(localized: page.titleKey))
        }
    }

    @Test("a result on the Settings root closes the search and shows the row in place")
    func aRootResultShowsTheRoot() async throws {
        try await withAccessibilityAutomation {
            let state = Screen.closed
            let row = SettingsRow.apiEndpoint
            let result = try #require(SettingsSearch.results(for: row.label, in: state).first { $0.row == row })
            let list = SettingsList(sheets: SettingsSheetState(), query: row.label)
            let (window, host) = try Screen.show(list, state: state, height: 874)
            defer { window.isHidden = true }
            try await waitUntil { Screen.link(labeled: result.text, in: host) != nil }

            _ = try #require(Screen.link(labeled: result.text, in: host)).accessibilityActivate()

            try await waitUntil {
                Screen.elements(in: host).contains { element in
                    let frame = element.accessibilityFrame
                    return element.accessibilityLabel == row.label && window.bounds.contains(CGPoint(x: frame.midX, y: frame.midY))
                }
            }
            #expect(Screen.depth(in: host) == 1)
        }
    }

    @Test("More's gear opens the Settings view More builds")
    func settingsFromMoresGear() async throws {
        try await withAccessibilityAutomation {
            let window = try MoreScreen.window(
                width: 402, height: 874,
                settings: SettingsView().environment(\.settingsState, Screen.closed).environment(AppPreferences()),
                feature: EmptyView()
            )
            window.makeKeyAndVisible()
            defer { window.isHidden = true }
            let root = try #require(window.rootViewController)
            try await waitUntil { MoreScreen.gear(in: window) != nil }

            #expect(MoreScreen.gear(in: window)?.accessibilityActivate() == true)

            let accent = String(localized: "settings_accent_gradient_custom")
            try await waitUntil { Screen.link(labeled: accent, in: root) != nil }
            #expect(Screen.depth(in: root) == 2)
        }
    }

    @Test("Settings' sheets, pushed as More pushes Settings, need no environment object but the app")
    func sheetsNeedOnlyTheApp() async throws {
        try await withAccessibilityAutomation {
            let label = "Settings sheets host"
            let window = try MoreScreen.window(
                width: 402, height: 874,
                settings: Text(verbatim: label).modifier(SettingsSheets(state: SettingsSheetState())),
                feature: EmptyView()
            )
            window.makeKeyAndVisible()
            defer { window.isHidden = true }
            let root = try #require(window.rootViewController)
            try await waitUntil { MoreScreen.gear(in: window) != nil }

            #expect(MoreScreen.gear(in: window)?.accessibilityActivate() == true)

            try await waitUntil { Screen.depth(in: root) == 2 && accessibilityElement(labeled: label, in: root.view) != nil }
        }
    }
}

#endif
