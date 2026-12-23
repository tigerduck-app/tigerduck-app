import Defaults
import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct SyncedDisplayStoreTests {
    typealias Fixtures = NotificationSettingsFixtures

    private static let at = ClubSubscriptionsDocumentTests.at

    private static func withEmptyStores(_ body: () async throws -> Void) async throws {
        try await withExclusiveRealDefaults {
            let held = (HeldScheduleDisplay(), HeldHomeArrangement())
            defer {
                held.0.restore()
                held.1.restore()
            }
            Defaults.reset(.scheduleDisplayDocument, .scheduleDisplayPushPending, .homeLayoutDocument, .homeLayoutPushPending)
            try await body()
        }
    }

    @Test("a setting left as it shows writes nothing; a change is stamped and unsent, and so is a change back to the default")
    func displaySettings() async throws {
        try await Self.withEmptyStores {
            var clock = Self.at(1).date
            let display = ScheduleDisplay(now: { clock })
            var changes = 0
            display.box.onChange = { changes += 1 }

            display.set(.room, true, for: testSignIn)
            display.setCardTextScale(CourseCardFontScale.default, for: testSignIn)
            #expect(display.box.document == ScheduleDisplayDocument())
            #expect(!display.box.hasUnsentChanges)

            display.set(.room, false, for: testSignIn)
            #expect(!display.isOn(.room))
            #expect(display.box.hasUnsentChanges)
            clock = Self.at(2).date
            display.set(.room, true, for: testSignIn)
            display.setCardTextScale(0.83, for: testSignIn)

            #expect(display.box.document.flags == [.room: StampedValue(value: true, at: Self.at(2))])
            #expect(abs(display.cardTextScale - 0.85) < 1e-9)
            #expect(changes == 3)
            #expect(ScheduleDisplay().isOn(.room))
            #expect(abs(ScheduleDisplay().cardTextScale - 0.85) < 1e-9)

            display.forget()
            #expect(display.box.document == ScheduleDisplayDocument())
            #expect(!display.box.hasUnsentChanges)
            #expect(Defaults[.scheduleDisplayDocument] == nil)
        }
    }

    @Test("a change made for a sign-in that has ended is not kept, and one made in the demo is kept without anything to send")
    func anEndedSignInAndTheDemo() async throws {
        try await Self.withEmptyStores {
            let series = SignInSeries()
            let ended = series.currentSignIn
            series.startDemo()

            ScheduleDisplay().set(.room, false, for: ended)
            HomeArrangement().setTabs([.home], for: ended)
            #expect(Defaults[.scheduleDisplayDocument] == nil)
            #expect(Defaults[.homeLayoutDocument] == nil)

            let display = ScheduleDisplay()
            display.set(.room, false, for: series.currentSignIn)
            #expect(!display.isOn(.room))
            #expect(!display.box.hasUnsentChanges)
        }
    }

    @Test("a change made while a sync was out stays, with its unsent mark, until the server holds it; the widgets' text size follows what is taken and the account's end")
    func aChangeDuringASync() async throws {
        try await Self.withEmptyStores {
            let suite = "SyncedDisplayStoreTests.\(UUID().uuidString)"
            defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
            let widgets = CourseCardFontScaleStore(appGroupIdentifier: suite)
            var clock = Self.at(5).date
            let display = ScheduleDisplay(now: { clock }, widgetTextScale: widgets)
            display.set(.room, false, for: testSignIn)
            var server = ScheduleDisplayDocument(flags: [.room: StampedValue(value: true, at: Self.at(1))])
            server.cardTextScale = StampedValue(value: 0.8, at: Self.at(1))

            display.box.adopt(server, for: testSignIn)

            #expect(!display.isOn(.room))
            #expect(display.box.hasUnsentChanges)
            #if os(iOS)
            #expect(abs(widgets.read() - 0.8) < 1e-9)
            #endif

            display.box.adopt(display.box.document, for: testSignIn)
            #expect(!display.box.hasUnsentChanges)

            clock = Self.at(6).date
            display.forget()
            #expect(widgets.read() == CourseCardFontScale.default)
        }
    }

    @Test("saving the sections the home page starts with writes nothing; a reorder is kept, read back in order and unsent")
    func sections() async throws {
        try await Self.withEmptyStores {
            let home = HomeArrangement()
            let layout = HomeLayout()
            layout.loadSavedLayout()
            let initial = layout.sections
            try #require(initial.count == 2)

            home.setSections(initial, insteadOf: initial, for: testSignIn)
            #expect(home.sections == nil)
            #expect(!home.box.hasUnsentChanges)

            home.setSections(initial.reversed(), insteadOf: initial, for: testSignIn)

            #expect(HomeArrangement().sections?.map(\.id) == initial.reversed().map(\.id))
            #expect(HomeArrangement().sections?.map(\.sortOrder) == [0, 1])
            #expect(home.box.hasUnsentChanges)
        }
    }

    @Test("the home page shows a layout taken from another device, and the sections every account starts with once the account ends")
    func theHomePageFollowsTheStore() async throws {
        try await Self.withEmptyStores {
            let layout = HomeLayout()
            layout.loadSavedLayout()
            let initial = layout.sections
            var other = HomeLayoutDocument()
            other.set(.layout, to: initial.reversed().map(HomeSectionWire.init), at: Self.at(1))

            HomeArrangement.shared.box.adopt(other, for: testSignIn)
            layout.showSavedLayout()
            #expect(layout.sections.map(\.id) == initial.reversed().map(\.id))

            HomeArrangement.shared.forget()
            layout.showSavedLayout()
            #expect(layout.sections == initial)
        }
    }

    @Test("a section removed here stays removed when the store reports the save, and a change of the tabs alone leaves an unsaved order as it is")
    func theHomePageKeepsItsOwnEdits() async throws {
        try await Self.withEmptyStores {
            let layout = HomeLayout()
            layout.loadSavedLayout()
            let first = try #require(layout.sections.first)

            layout.removeSection(first)
            layout.showSavedLayout()
            #expect(layout.sections.map(\.id) == ["upcoming-assignments"])

            layout.addSection(type: .custom, title: "Mine")
            layout.sections.reverse()
            let unsaved = layout.sections.map(\.id)
            HomeArrangement.shared.setTabs([.home, .calendar], for: testSignIn)
            layout.showSavedLayout()
            #expect(layout.sections.map(\.id) == unsaved)
        }
    }

    @Test("sections removed, removed and added again, or all removed are the same after a relaunch")
    func aRelaunchShowsWhatWasSaved() async throws {
        func relaunched() -> [HomeSection.HomeSectionType] {
            let layout = HomeLayout()
            layout.loadSavedLayout()
            return layout.sections.map(\.type)
        }
        try await Self.withEmptyStores {
            let layout = HomeLayout()
            layout.loadSavedLayout()
            let classes = try #require(layout.sections.first { $0.type == .todayCourses })

            layout.removeSection(classes)
            #expect(relaunched() == [.upcomingAssignments])

            layout.addSection(type: classes.type, title: classes.title)
            #expect(relaunched() == [.upcomingAssignments, .todayCourses])

            for section in layout.sections { layout.removeSection(section) }
            #expect(relaunched().isEmpty)
        }
    }

    @Test("the tabs are the default until chosen; a tab this build does not show is left out of the bar")
    func tabs() async throws {
        try await Self.withEmptyStores {
            let home = HomeArrangement()
            #expect(home.tabs == AppFeature.defaultTabs)

            home.setTabs(AppFeature.defaultTabs, for: testSignIn)
            #expect(home.box.document == HomeLayoutDocument())

            home.setTabs([.home, .calendar], for: testSignIn)
            #expect(HomeArrangement().tabs == [.home, .calendar])

            var other = HomeLayoutDocument()
            other.set(.tabs, to: ["home", "notATab", "library"], at: Self.at(600_000))
            home.box.adopt(other, for: testSignIn)
            #expect(home.tabs == [.home, .library])
        }
    }

    @Test("tabs a newer build wrote leave this device its own, with nothing left to send")
    func newerTabsLeaveTheDevicesOwn() async throws {
        try await Self.withEmptyStores {
            let home = HomeArrangement()
            home.setTabs([.home, .calendar], for: testSignIn)
            let newer = HomeLayoutDocument(json: Data(
                #"{"tabs": {"value": [{"group": ["gpa"]}], "format": 2, "at": "\#(Self.at(1).text)"}}"#.utf8
            ))
            try #require(newer.parts[.tabs] != nil && newer.readable(.tabs) == nil)

            home.box.adopt(HomeLayoutDocument.merged(local: home.box.document, server: newer), for: testSignIn)

            #expect(home.tabs == [.home, .calendar])
            #expect(!home.box.hasUnsentChanges)
            #expect(HomeArrangement().tabs == [.home, .calendar])
        }
    }

    @Test("with TigerSync off a change is kept on the device and nothing is asked of the backend; turning it on sends it")
    func nothingIsSentWithTigerSyncOff() async throws {
        try await Self.withEmptyStores {
            let syncWasOn = Defaults[.cloudSyncEnabled]
            defer { Defaults[.cloudSyncEnabled, for: testSignIn] = syncWasOn }
            Defaults[.cloudSyncEnabled, for: testSignIn] = false
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let url = baseURL.appendingPathComponent("settings/schedule_display")
            let display = ScheduleDisplay()
            let syncer = StampedDocumentSyncer(store: display.box, startingSignIn: { testSignIn }) { _ in
                SettingsAPIStub.makeClient(baseURL: baseURL)
            }
            display.set(.room, false, for: testSignIn)

            #expect(await syncer.sync() == .skipped)
            syncer.retryUnacknowledged()
            #expect(SettingsAPIStub.requests(for: url).isEmpty)
            #expect(!display.isOn(.room))

            Defaults[.cloudSyncEnabled, for: testSignIn] = true
            SettingsAPIStub.enqueue(Fixtures.notFound(), for: url)
            SettingsAPIStub.enqueue(try Fixtures.written(revision: 1), for: url)

            #expect(await syncer.sync() == .synced)
            #expect(SettingsAPIStub.requests(for: url).map(\.httpMethod) == ["GET", "PUT"])
            #expect(!display.box.hasUnsentChanges)
        }
    }
}
