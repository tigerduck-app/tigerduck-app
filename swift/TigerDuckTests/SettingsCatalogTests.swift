import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct SettingsCatalogTests {
    static let everyRowShown = SettingsState(
        school: .init(isSignedIn: true), library: .init(isSignedIn: true), usesEnglishClassroomNames: true, hasFlipToLibrary: true, hasSchoolMail: true,
        hasWhatsNew: true, hasMoodleApp: true, hasPairedWatch: true, hasImportedClassTables: true
    )

    @Test("every row has a translated title and every page has a row")
    func everyRowHasATitleAndAPlace() {
        for row in SettingsRow.allCases {
            #expect(row.label != String(describing: row.titleKey.key), "\(row) has no translation")
        }
        for page in PageSettings.allCases {
            #expect(!page.rows.isEmpty, "\(page) lists no row")
        }
    }

    @Test("with every row shown, a search for a row's title finds it")
    func eachRowIsFoundByItsTitle() {
        for row in SettingsRow.allCases {
            let found = SettingsSearch.results(for: row.label, in: Self.everyRowShown).map(\.row)
            #expect(found.contains(row), "\(row) is not found by its own title")
        }
    }

    @Test("a row its condition hides is not listed")
    func hiddenRowsAreNotListed() {
        var chinese = Self.everyRowShown
        chinese.isChineseUI = true
        for row in [SettingsRow.englishCourseNames, .englishClassroomNames, .mandarinClassroomNames] {
            #expect(!Self.found(row, in: chinese))
        }
        var noClassroomNames = Self.everyRowShown
        noClassroomNames.usesEnglishClassroomNames = false
        #expect(!Self.found(.mandarinClassroomNames, in: noClassroomNames))
        #expect(Self.found(.englishClassroomNames, in: noClassroomNames))

        let bare = SettingsState()
        for row in [SettingsRow.flipToLibrary, .mailNotifications, .mailAccount, .whatsNew, .moodleOpenIn, .classTableList, .classTableExport,
                    .accentGradientOnWatch] {
            #expect(!Self.found(row, in: bare))
        }
        #expect(!PageSettings.library.isShown(in: bare))
        #expect(!PageSettings.mail.isShown(in: bare))
        #expect(PageSettings.home.isShown(in: bare))
    }

    @Test("the Watch's gradient switch is listed only while a Watch is paired")
    func theWatchGradientNeedsAPairedWatch() {
        var unpaired = Self.everyRowShown
        unpaired.hasPairedWatch = false
        #expect(!SettingsRow.accentGradientOnWatch.isShown(in: unpaired))
        #expect(!Self.found(.accentGradientOnWatch, in: unpaired))
        #expect(Self.found(.accentGradientOnWidgets, in: unpaired))
        #expect(PageSettings.accentGradient.isShown(in: unpaired))
        #expect(Self.found(.accentGradientOnWatch, in: Self.everyRowShown))
    }

    @Test("a moved row is found under the screen that now holds it")
    func movedRowsReadTheirNewPlace() {
        let notifications = String(localized: "settings_section_notifications")
        for row in [SettingsRow.notificationPermissions, .liveActivity, .assignmentReminders, .bulletinPush,
                    .mailNotifications, .moodleNotifications] {
            #expect(row.place == .section(.notifications))
            #expect(SettingsSearch.path(of: row) == [notifications, row.label], "\(row)")
        }
        let moved: [(SettingsRow, PageSettings)] = [
            (.accentGradientOnWidgets, .accentGradient), (.accentGradientOnWatch, .accentGradient),
            (.accentGradientOnLiveActivities, .accentGradient), (.serverStatus, .aboutOthers),
            (.addressBar, .browser), (.moodleOpenIn, .moodle),
        ]
        for (row, page) in moved {
            #expect(row.place == .page(page))
            let result = SettingsSearch.results(for: row.label, in: Self.everyRowShown).first { $0.row == row }
            #expect(result?.path == [String(localized: page.section.titleKey), String(localized: page.titleKey), row.label], "\(row)")
        }
        #expect(SettingsRow.bulletinPush.label == String(localized: "bulletin_notifications_title"))
    }

    @Test("a row its gate closes is still listed")
    func disabledRowsAreListed() {
        let closed = SettingsState(hasFlipToLibrary: true, hasSchoolMail: true)
        for row in SettingsRow.allCases where row.gate != nil {
            #expect(row.closedReason(in: closed) != nil)
            #expect(Self.found(row, in: closed), "\(row) is missing while its gate is closed")
        }
    }

    @Test("a page's ⋯ shows while one of its settings can be changed")
    func aPageMenuNeedsAnOpenRow() {
        let closed = SettingsState(hasFlipToLibrary: true, hasSchoolMail: true)
        #expect(!PageSettings.library.hasMenu(in: closed))
        #expect(PageSettings.home.hasMenu(in: closed))
        #expect(PageSettings.mail.hasMenu(in: closed))
        var signedIn = closed
        signedIn.library.isSignedIn = true
        #expect(PageSettings.library.hasMenu(in: signedIn))
    }

    @Test("without flip-to-library, the library's ⋯ shows while signed in, for its sign-out")
    func theLibraryMenuHoldsTheSignOut() {
        var state = SettingsState(hasFlipToLibrary: false)
        #expect(!PageSettings.library.hasMenu(in: state))
        state.library.isSignedIn = true
        #expect(PageSettings.library.hasMenu(in: state))
        #expect(!PageSettings.library.isShown(in: state))
    }

    @Test("matching ignores case and width, and takes words from the page name and the title")
    func matchingIgnoresCaseAndWidth() throws {
        let label = SettingsRow.showClassroom.label
        #expect(Self.found(.showClassroom, query: label.uppercased()))
        #expect(Self.found(.showClassroom, query: label.lowercased()))
        let latinLetters = SettingsRow.tigerSync.label
        let wide = try #require(latinLetters.applyingTransform(.fullwidthToHalfwidth, reverse: true))
        #expect(wide != latinLetters)
        #expect(Self.found(.tigerSync, query: wide))

        let page = String(localized: PageSettings.classTable.titleKey)
        let pageRows = SettingsSearch.results(for: page, in: Self.everyRowShown).map(\.row)
        #expect(Set(PageSettings.classTable.rows).isSubset(of: Set(pageRows)))
        #expect(SettingsSearch.results(for: "   ", in: Self.everyRowShown).isEmpty)
        #expect(SettingsSearch.results(for: "\(page) zzzz-no-such-setting", in: Self.everyRowShown).isEmpty)
    }

    @Test("a result is named by its root section, its page and its title")
    func aResultReadsSectionPageThenTitle() throws {
        let result = try #require(SettingsSearch.results(for: SettingsRow.showClassroom.label, in: Self.everyRowShown)
            .first { $0.row == .showClassroom })
        let names = [String(localized: "settings_section_pages"), String(localized: PageSettings.classTable.titleKey),
                     SettingsRow.showClassroom.label]
        #expect(result.text == names.joined(separator: " › "))
        #expect(result.route == [.page(.classTable)])
        #expect(result.mark == .row(.showClassroom))
        #expect(SettingsSearch.path(of: .tigerSync) == [SettingsRow.tigerSync.label])
    }

    @Test("each gate opens on its own condition")
    func eachGateOpensOnItsCondition() {
        let closed = SettingsState()
        #expect(SettingsGate.tigerSync.isOpen(in: SettingsState(isCloudSyncOn: true)))
        #expect(SettingsGate.schoolSignIn.isOpen(in: SettingsState(school: .init(isSignedIn: true))))
        #expect(SettingsGate.mailSignIn.isOpen(in: SettingsState(mail: .init(isSignedIn: true))))
        #expect(SettingsGate.librarySignIn.isOpen(in: SettingsState(library: .init(isSignedIn: true))))
        for gate in [SettingsGate.tigerSync, .schoolSignIn, .mailSignIn, .librarySignIn] {
            #expect(!gate.isOpen(in: closed))
        }
    }

    @Test("a root row's path is its section and its title, said once where they read the same")
    func aRootRowReadsItsSection() {
        #expect(SettingsSearch.path(of: .apiEndpoint)
            == [String(localized: SettingsSection.other.titleKey), SettingsRow.apiEndpoint.label])
        #expect(SettingsSearch.path(of: .tigerSync) == [SettingsRow.tigerSync.label])
        #expect(SettingsSearch.path(of: .serverStatus) == [String(localized: SettingsSection.about.titleKey),
                                                           SettingsRow.aboutOthers.label, SettingsRow.serverStatus.label])
    }

    @Test("a nested item reads every screen on its way and opens each of them")
    func aNestedItemReadsItsWay() throws {
        let state = SettingsState(isCloudSyncOn: true)
        let courses = String(localized: "cloud_sync_course_colours")
        let content = String(localized: "sync_content_nav_label")
        let synced = try #require(SettingsSearch.results(for: courses, in: state).first { $0.route == [.tigerSync, .syncContent] })
        #expect(synced.path == [SettingsRow.tigerSync.label, content, courses])
        #expect(synced.mark == .item(courses, section: nil, on: .syncContent))
        #expect(synced.row == .tigerSync)

        let data = String(localized: "settings_storage_browser_data")
        let results = SettingsSearch.results(for: data, in: state)
        let other = String(localized: SettingsSection.other.titleKey)
        let onStorage = try #require(results.first { $0.route == [.storage] })
        #expect(onStorage.path == [other, SettingsRow.storage.label, String(localized: "settings_browser_in_app"), data])
        let onBrowser = try #require(results.first { $0.route == [.page(.browser)] })
        #expect(onBrowser.path == [other, String(localized: PageSettings.browser.titleKey), SettingsRow.websiteData.label, data])
        #expect(onStorage.mark != onBrowser.mark)
    }

    @Test("an item behind a closed gate, or one its screen hides in this state, is not found")
    func hiddenItemsAreNotFound() {
        let preparing = String(localized: "live_activity_status_class_preparing")
        #expect(!SettingsSearch.results(for: preparing, in: SettingsState()).contains { $0.route == [.liveActivity] })
        #expect(SettingsSearch.results(for: preparing, in: SettingsState(isCloudSyncOn: true))
            .contains { $0.route == [.liveActivity] })

        for state in [SettingsState(isCloudSyncOn: true, isCourseSyncOn: false), SettingsState(canTurnOnSync: true)] {
            #expect(state.canTurnOnSync || SettingsRow.liveActivity.closedReason(in: state) == nil)
            #expect(!SettingsSearch.results(for: preparing, in: state).contains { $0.route == [.liveActivity] })
        }

        let colours = String(localized: "cloud_sync_course_colours")
        for state in [SettingsState(), SettingsState(isCloudSyncOn: true, isCourseSyncOn: false)] {
            #expect(!SettingsSearch.results(for: colours, in: state).contains { $0.route.last == .syncContent })
        }

        let mail = SettingsState(mail: .init(isSignedIn: true), hasSchoolMail: true)
        let start = String(localized: "school_mail_quiet_hours_start")
        #expect(!SettingsSearch.results(for: start, in: mail).contains { $0.route == [.mailNotifications] })
        var quiet = mail
        quiet.isMailQuietHoursOn = true
        #expect(SettingsSearch.results(for: start, in: quiet).contains { $0.route == [.mailNotifications] })

        let calendar = AppFeature.calendar.displayName
        var full = SettingsState()
        full.tabs = AppFeature.defaultTabs
        #expect(!full.tabs.contains(.calendar) && full.tabs.count == AppFeature.maxTabs)
        #expect(!SettingsSearch.results(for: calendar, in: full).contains { $0.route == [.tabEditor] })
        full.tabs.removeLast()
        #expect(SettingsSearch.results(for: calendar, in: full).contains { $0.route == [.tabEditor] })
    }

    @Test("two items of one label on a screen are told apart by their sections")
    func sameLabelsKeepTheirOwnMarks() {
        let preparing = String(localized: "live_activity_status_class_preparing")
        let found = SettingsSearch.results(for: preparing, in: SettingsState(isCloudSyncOn: true)).filter { $0.route == [.liveActivity] }
        #expect(found.map(\.mark) == [
            .item(preparing, section: String(localized: "live_activity_settings_section_display_scenarios"), on: .liveActivity),
            .item(preparing, section: String(localized: "live_activity_settings_section_timing"), on: .liveActivity),
        ])
        #expect(Set(found.map(\.path)).count == 2)
    }

    @Test("every item of every screen is found by its own title, under one mark of its own")
    func everyItemIsFoundOnce() {
        var state = Self.everyRowShown
        state.school.isSignedIn = true
        state.mail.isSignedIn = true
        state.isCloudSyncOn = true
        state.isMailQuietHoursOn = true
        func titles(on screen: SettingsDestination) -> [String] {
            screen.items(in: state).flatMap { [$0.title] + ($0.opens.map(titles) ?? []) }
        }
        let results = SettingsRow.allCases.compactMap(\.itemsOn).flatMap(titles).flatMap {
            SettingsSearch.results(for: $0, in: state)
        }
        let items = results.filter { if case .item = $0.mark { true } else { false } }
        #expect(!items.isEmpty)
        for screen in Set(items.compactMap(\.route.last)) {
            let listed = screen.items(in: state).map(\.title)
            let found = Set(items.filter { $0.route.last == screen }.map(\.mark))
            #expect(found.count == listed.count, "\(screen) lists \(listed), found \(found.count)")
        }
    }

    @Test("a flash whose row is rebuilt goes on, and one whose row does not come back ends, so it does not flash later")
    func aStoppedFlashEnds() async throws {
        let jump = SettingsJump()
        jump.flashing = .row(.storage)
        jump.stopped(.row(.storage))
        jump.pulsing(.row(.storage))
        try await Task.sleep(for: SettingsJump.rebuildWait * 2)
        #expect(jump.flashing == .row(.storage))

        jump.stopped(.row(.storage))
        try await waitUntil { jump.flashing == nil }
    }

    @Test("leaving a screen ends its flash at once and drops the pending end, and leaving another screen does not")
    func leavingAScreenEndsItsFlash() async throws {
        let jump = SettingsJump()
        let mark = SettingsMark.item("Item", section: nil, on: .storage)
        jump.flashing = mark
        jump.stopped(mark)
        jump.left(nil)
        jump.left(.page(.moodle))
        #expect(jump.flashing == mark)

        jump.left(.storage)
        #expect(jump.flashing == nil)
        jump.flashing = mark
        try await Task.sleep(for: SettingsJump.rebuildWait * 2)
        #expect(jump.flashing == mark)

        jump.flashing = .row(.apiEndpoint)
        jump.left(nil)
        #expect(jump.flashing == nil)
    }

    @Test("with Reduce Motion the row stays lit for the flash instead of pulsing")
    func reduceMotionHoldsTheHighlight() {
        #expect(SettingsJump.pulseAnimation(reduceMotion: true) == nil)
        #expect(SettingsJump.pulseAnimation(reduceMotion: false) != nil)
        let steps = 0..<SettingsJump.pulses * 2
        #expect(steps.map { SettingsJump.glow(at: $0, reduceMotion: true) }.allSatisfy { $0 == SettingsJump.peakOpacity })
        #expect(Set(steps.map { SettingsJump.glow(at: $0, reduceMotion: false) }) == [0, SettingsJump.peakOpacity])
    }

    @Test("Sync content lists the class table alone while that is off, and is not reached with TigerSync off")
    func syncContentFollowsTheClassTable() {
        func keys(_ state: SettingsState) -> [String] { SettingsDestination.syncContent.items(in: state).flatMap(\.localizationKeys) }
        #expect(keys(SettingsState(isCloudSyncOn: true, isCourseSyncOn: false)) == ["cloud_sync_class_table"])
        #expect(keys(SettingsState(isCloudSyncOn: true)) == [
            "cloud_sync_class_table", "cloud_sync_course_colours", "cloud_sync_custom_course_names", "cloud_sync_assignments",
        ])
        #expect(!SettingsDestination.tigerSync.items(in: SettingsState()).contains { $0.opens == .syncContent })
        #expect(SettingsDestination.tigerSync.items(in: SettingsState(isCloudSyncOn: true)).contains { $0.opens == .syncContent })
    }

    static let screens = PageSettings.allCases.map(SettingsDestination.page) + [
        .notificationPermissions, .liveActivity, .assignmentReminders, .mailNotifications, .tigerSync,
        .syncContent, .appIcon, .apiEndpoint, .storage, .tabEditor, .courseNameSize,
    ]

    /// Most of these screens need the app's environment, which the test host never builds, so the
    /// keys are matched against their source.
    static let sources: [SettingsDestination: [String]] = [
        .notificationPermissions: ["Features/Settings/Components/NotificationPermissionSettingsView.swift"],
        .liveActivity: ["Features/Settings/Components/LiveActivitySettingsView.swift"],
        .mailNotifications: ["Features/SchoolMail/MailNotificationSettingsView.swift"],
        .tigerSync: ["Features/Settings/Components/CloudSyncSettingsView.swift"],
        .syncContent: ["Features/Settings/Components/SyncContentToggles.swift", "Stores/Sync/SyncSwitches.swift"],
        .apiEndpoint: ["Debug/DebugEndpointView.swift"],
        .storage: ["Features/Settings/Components/StorageSettingsView.swift"],
        .tabEditor: ["Features/Settings/Components/TabEditorView.swift"],
        .courseNameSize: ["Features/Settings/Components/FontSizeSettingsView.swift"],
    ]

    @Test("every key an item of a screen is listed by is in that screen's source, beside its marks")
    func everyItemKeyIsOnItsScreen() throws {
        var state = SettingsState(
            school: .init(isSignedIn: true), library: .init(isSignedIn: true), mail: .init(isSignedIn: true),
            isCloudSyncOn: true, hasSchoolMail: true, isMailQuietHoursOn: true
        )
        state.tabs = [.home]
        let reached = Set(SettingsRow.allCases.compactMap(\.itemsOn) + Self.screens.flatMap { screen in
            screen.items(in: state).compactMap(\.opens)
        })
        #expect(reached.isSubset(of: Self.screens))
        let app = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "TigerDuck")
        for screen in Self.screens {
            let keys = screen.items(in: state).flatMap(\.localizationKeys)
            guard !keys.isEmpty else { continue }
            let files = try #require(Self.sources[screen], "\(screen) has no source listed")
            let source = try files.map { try String(contentsOf: app.appending(path: $0), encoding: .utf8) }.joined()
            #expect(source.contains(".settingsItem("), "\(screen)")
            for key in keys {
                #expect(source.contains("\"\(key)\""), "\(screen) lists \(key), which its source does not name")
            }
        }
    }

    @Test("a row's own title lists none of its screen's items but those named with it")
    func aRowsTitleListsItsNamesakesOnly() {
        let state = SettingsState(isCloudSyncOn: true)
        let storage = SettingsSearch.results(for: SettingsRow.storage.label, in: state)
        #expect(!storage.contains { $0.route == [.storage] })
        let total = String(localized: "settings_storage_total")
        #expect(SettingsSearch.results(for: "\(SettingsRow.storage.label) \(total)", in: state).contains { $0.route == [.storage] })
    }

    private static func found(_ row: SettingsRow, in state: SettingsState) -> Bool {
        SettingsSearch.results(for: row.label, in: state).contains { $0.row == row }
    }

    private static func found(_ row: SettingsRow, query: String) -> Bool {
        SettingsSearch.results(for: query, in: everyRowShown).contains { $0.row == row }
    }
}
