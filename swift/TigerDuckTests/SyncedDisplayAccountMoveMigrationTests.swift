import Defaults
import Foundation
import Testing
@testable import TigerDuck

private let doneKey = "SyncedDisplayAccountMoveMigration.v1.done"
private let earlierKeys = [
    "alwaysShowPeriodsABC", "showClassroomInClassTable", "pinTodayCoursesOnClassTable", "outlineRequiredCourses", "homeSectionLayout",
]

@MainActor
struct SyncedDisplayAccountMoveMigrationTests {
    private static let before = DocumentStamp(Date(timeIntervalSince1970: 0))

    private static func atAnUpdate(_ body: (CourseCardFontScaleStore) throws -> Void) async throws {
        try await withExclusiveRealDefaults {
            let names = earlierKeys + [doneKey, Defaults.Keys.configuredTabsData.name]
            let saved = names.map { UserDefaults.standard.object(forKey: $0) }
            let held = (HeldScheduleDisplay(), HeldHomeArrangement())
            let suite = "SyncedDisplayAccountMove.\(UUID().uuidString)"
            defer {
                for (name, value) in zip(names, saved) {
                    if let value { UserDefaults.standard.set(value, forKey: name) } else { UserDefaults.standard.removeObject(forKey: name) }
                }
                held.0.restore()
                held.1.restore()
                UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
            }
            for name in names { UserDefaults.standard.removeObject(forKey: name) }
            ScheduleDisplay.shared.forget()
            HomeArrangement.shared.forget()
            try body(CourseCardFontScaleStore(appGroupIdentifier: suite))
        }
    }

    private static func keepEarlier(room: Bool, outline: Bool, sections: [HomeSection], tabs: [String]) throws {
        UserDefaults.standard.set(room, forKey: "showClassroomInClassTable")
        UserDefaults.standard.set(outline, forKey: "outlineRequiredCourses")
        UserDefaults.standard.set(false, forKey: "alwaysShowPeriodsABC")
        UserDefaults.standard.set(try JSONEncoder().encode(sections), forKey: "homeSectionLayout")
        Defaults[.configuredTabsData] = try JSONEncoder().encode(tabs)
    }

    private static let sections = [
        HomeSection(id: "mine", type: .custom, title: "Mine", sortOrder: 0, isVisible: true, widgets: [
            WidgetItem(id: "w1", feature: .library, size: .small),
        ]),
    ]

    @Test("What the device held goes to the student signed in: each value that differs from its default, older than any change and unsent; the old keys go")
    func signedIn() async throws {
        try await Self.atAnUpdate { textScale in
            try Self.keepEarlier(room: false, outline: false, sections: Self.sections, tabs: ["home", "calendar"])
            textScale.write(0.8)

            SyncedDisplayAccountMoveMigration.runIfNeeded(signedIn: true, textScale: textScale)

            let display = ScheduleDisplay.shared
            #expect(display.box.document.flags == [.room: StampedValue(value: false, at: Self.before)])
            #expect(abs((display.box.document.cardTextScale?.value ?? 0) - 0.75) < 1e-9)
            #expect(display.box.document.cardTextScale?.at == Self.before)
            #expect(display.box.hasUnsentChanges)
            let home = HomeArrangement.shared
            #expect(home.sections == Self.sections)
            #expect(home.tabs == [.home, .calendar])
            #expect(home.box.document.parts.values.map { $0.read?.at } == [Self.before, Self.before])
            #expect(home.box.hasUnsentChanges)
            for name in earlierKeys + [Defaults.Keys.configuredTabsData.name] {
                #expect(UserDefaults.standard.object(forKey: name) == nil, "\(name)")
            }

            try Self.keepEarlier(room: true, outline: true, sections: [], tabs: ["home"])
            SyncedDisplayAccountMoveMigration.runIfNeeded(signedIn: true, textScale: textScale)
            #expect(display.box.document.flags.keys.map(\.rawValue) == ["room"])
            #expect(home.tabs == [.home, .calendar])
        }
    }

    @Test("Values still at their defaults are not written, so a device that never changed a setting cannot replace one that did")
    func defaultsAreNotWritten() async throws {
        try await Self.atAnUpdate { textScale in
            Defaults[.configuredTabsData] = try JSONEncoder().encode(AppFeature.defaultTabs.map(\.rawValue))
            UserDefaults.standard.set(try JSONEncoder().encode(HomeLayout.defaultSections()), forKey: "homeSectionLayout")
            UserDefaults.standard.set(true, forKey: "showClassroomInClassTable")
            UserDefaults.standard.set(false, forKey: "pinTodayCoursesOnClassTable")

            SyncedDisplayAccountMoveMigration.runIfNeeded(signedIn: true, textScale: textScale)

            #expect(ScheduleDisplay.shared.box.document == ScheduleDisplayDocument())
            #expect(HomeArrangement.shared.box.document == HomeLayoutDocument())
            #expect(!ScheduleDisplay.shared.box.hasUnsentChanges)
            #expect(!HomeArrangement.shared.box.hasUnsentChanges)
        }
    }

    @Test("A choice another device's document already holds is not replaced by the device's older one")
    func aNewerChoiceStays() async throws {
        try await Self.atAnUpdate { textScale in
            let chosen = StampedValue(value: true, at: ClubSubscriptionsDocumentTests.at(1))
            ScheduleDisplay.shared.box.adopt(ScheduleDisplayDocument(flags: [.room: chosen]), for: AccountSession.school.currentSignIn)
            UserDefaults.standard.set(false, forKey: "showClassroomInClassTable")

            SyncedDisplayAccountMoveMigration.runIfNeeded(signedIn: true, textScale: textScale)

            #expect(ScheduleDisplay.shared.box.document.flags == [.room: chosen])
        }
    }

    @Test("With nobody signed in the device's values go to nobody, and the widgets' text scale goes back to the default")
    func signedOut() async throws {
        try await Self.atAnUpdate { textScale in
            try Self.keepEarlier(room: false, outline: true, sections: Self.sections, tabs: ["home", "calendar"])
            textScale.write(0.8)

            SyncedDisplayAccountMoveMigration.runIfNeeded(signedIn: false, textScale: textScale)

            #expect(ScheduleDisplay.shared.box.document == ScheduleDisplayDocument())
            #expect(HomeArrangement.shared.box.document == HomeLayoutDocument())
            #expect(HomeArrangement.shared.tabs == AppFeature.defaultTabs)
            #expect(textScale.read() == CourseCardFontScale.default)
            for name in earlierKeys + [Defaults.Keys.configuredTabsData.name] {
                #expect(UserDefaults.standard.object(forKey: name) == nil, "\(name)")
            }
        }
    }

    @Test("A text size the student chose stays as large on screen at the nearest step; one never chosen takes the default", arguments: [
        (nil, nil), (1.0, 0.9), (1.1, nil), (0.6, 0.55), (1.2, 1.1),
    ] as [(Double?, Double?)])
    func textSize(chosen: Double?, kept: Double?) async throws {
        try await Self.atAnUpdate { textScale in
            if let chosen { textScale.write(chosen) }

            SyncedDisplayAccountMoveMigration.runIfNeeded(signedIn: true, textScale: textScale)

            let held = ScheduleDisplay.shared.box.document.cardTextScale
            #expect((held == nil) == (kept == nil))
            if let kept { #expect(abs((held?.value ?? 0) - kept) < 1e-9) }
            #expect(abs(ScheduleDisplay.shared.cardTextScale - (kept ?? CourseCardFontScale.default)) < 1e-9)
        }
    }
}
