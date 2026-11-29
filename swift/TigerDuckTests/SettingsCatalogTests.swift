import Foundation
import Testing
@testable import TigerDuck

struct SettingsCatalogTests {
    static let everyRowShown = SettingsState(
        library: .init(isSignedIn: true), usesEnglishClassroomNames: true, hasFlipToLibrary: true, hasSchoolMail: true,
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
        for row in [SettingsRow.flipToLibrary, .mailNotifications, .mailAccount, .whatsNew, .moodleOpenIn, .classTableList,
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
        for row in [SettingsRow.notificationPermissions, .liveActivity, .assignmentReminders, .classReminders, .bulletinPush,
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
            #expect(result?.path == [String(localized: page.titleKey), row.label], "\(row)")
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

    @Test("a result is named by its page and its title")
    func aResultReadsPageThenTitle() throws {
        let result = try #require(SettingsSearch.results(for: SettingsRow.showClassroom.label, in: Self.everyRowShown)
            .first { $0.row == .showClassroom })
        #expect(result.text == "\(String(localized: PageSettings.classTable.titleKey)) › \(SettingsRow.showClassroom.label)")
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

    private static func found(_ row: SettingsRow, in state: SettingsState) -> Bool {
        SettingsSearch.results(for: row.label, in: state).contains { $0.row == row }
    }

    private static func found(_ row: SettingsRow, query: String) -> Bool {
        SettingsSearch.results(for: query, in: everyRowShown).contains { $0.row == row }
    }
}
