import Foundation
import Testing
@testable import TigerDuck
import TigerDuckCore

@MainActor
struct WidgetSnapshotWriterTests {
    private struct NoReload: WidgetReloadCoordinator.Reloader {
        func reloadAllTimelines() {}
    }

    @MainActor
    private final class Screen {
        var isUnlocked = true
    }

    @Test func anUnchangedSnapshotIsNeitherRewrittenNorReloaded() throws {
        let suite = "WidgetSnapshotWriterTests.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let store = WidgetSnapshotStore(appGroupIdentifier: suite)
        let coordinator = WidgetReloadCoordinator(reloader: NoReload())
        let writer = WidgetSnapshotWriter(
            isLoggedIn: { true },
            accentColorHex: { 0x007AFF },
            store: store,
            coordinator: coordinator
        )
        writer.regenerate()
        let written = try #require(store.readSnapshot())
        let reload = try #require(coordinator.pendingTask)

        writer.regenerate()

        #expect(store.readSnapshot()?.generatedAt == written.generatedAt)
        #expect(coordinator.pendingTask == reload)
        withExtendedLifetime(writer) {}
    }

    @Test func aPenPalIsWrittenWithTheirNameAndTheOwnersColours() throws {
        let suite = "WidgetSnapshotWriterTests.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let store = WidgetSnapshotStore(appGroupIdentifier: suite)
        let term = CourseSelectionService.currentSemesterCode()
        let allows = PenPalAPI.Allows(latestClassTable: true, clubs: false, assignments: false)
        var record = ImportedPerson.PenPal(name: "王小明", pairedAt: Date(), allowsMe: allows, iAllow: allows)
        record.colors = [term: ["CS1010001": "#D35400"]]
        let courses = [
            SDCourse(courseNo: "CS1010001", courseName: "資料結構", schedule: [2: ["3", "4"]], semester: term),
            SDCourse(courseNo: "MA1010001", courseName: "微積分", schedule: [3: ["1"]], semester: term),
        ]
        let penPal = ImportedPerson(
            id: UUID(), studentId: "B11300009", nickname: "阿明", importedAt: Date(), sharedAt: nil,
            terms: [.init(semester: term, courseNos: courses.map(\.courseNo), courses: courses)], penPal: record
        )
        let writer = WidgetSnapshotWriter(
            isLoggedIn: { true }, accentColorHex: { 0x007AFF }, store: store,
            coordinator: WidgetReloadCoordinator(reloader: NoReload()), importedPeople: { [penPal] }
        )

        writer.regenerate()

        let written = try #require(store.readPeople().first)
        #expect((written.id, written.name) == (penPal.id.uuidString, "阿明"))
        #expect(written.snapshot.courses.map(\.courseNo) == ["CS1010001", "MA1010001"])
        #expect(written.snapshot.courses.first?.colorHex == 0xD35400)
        #expect(written.snapshot.courses.last?.colorHex
            == ColorState.unassignedHex(for: "MA1010001", palette: TigerDuckTheme.coursePaletteHexes))
        withExtendedLifetime(writer) {}
    }

    @MainActor
    private final class Settings {
        var appLanguage = LanguageManager.system
    }

    @Test func aNewLanguageAloneIsWrittenForTheWidgetsAndReloadsThem() throws {
        let suite = "WidgetSnapshotWriterTests.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let store = WidgetSnapshotStore(appGroupIdentifier: suite)
        let coordinator = WidgetReloadCoordinator(reloader: NoReload())
        let settings = Settings()
        let writer = WidgetSnapshotWriter(
            isLoggedIn: { true },
            accentColorHex: { 0x007AFF },
            language: { LanguageManager.language(of: settings.appLanguage) },
            store: store,
            coordinator: coordinator
        )
        writer.regenerate()
        #expect(store.language.read().tag == nil)

        for appLanguage in ["zh-Hant", "en", LanguageManager.system] {
            let reload = try #require(coordinator.pendingTask)
            settings.appLanguage = appLanguage
            writer.regenerate()

            #expect(store.language.read() == LanguageManager.language(of: appLanguage))
            #expect(coordinator.pendingTask != reload, "\(appLanguage)")
        }
        let reload = coordinator.pendingTask
        writer.regenerate()
        #expect(coordinator.pendingTask == reload)
    }

    @Test func aReloadNowSendsTheChangedSnapshotsReloadWithoutTheDebounce() async throws {
        let suite = "WidgetSnapshotWriterTests.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let store = WidgetSnapshotStore(appGroupIdentifier: suite)
        let reloads = WidgetReloadCoordinatorTests.FakeReloader()
        let timer = ManualSleeper()
        let writer = WidgetSnapshotWriter(
            isLoggedIn: { true },
            accentColorHex: { 0x007AFF },
            store: store,
            coordinator: WidgetReloadCoordinator(reloader: reloads, sleep: { await timer.sleep(for: $0) })
        )

        writer.regenerateAndReloadNow()

        #expect(store.readSnapshot() != nil)
        #expect(reloads.callCount == 1)
        writer.regenerateAndReloadNow()
        #expect(reloads.callCount == 1)
    }

    @Test func aReloadNowSendsTheReloadAnEarlierRegenerateLeftWaiting() async throws {
        let suite = "WidgetSnapshotWriterTests.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let store = WidgetSnapshotStore(appGroupIdentifier: suite)
        let reloads = WidgetReloadCoordinatorTests.FakeReloader()
        let timer = ManualSleeper()
        let writer = WidgetSnapshotWriter(
            isLoggedIn: { true },
            accentColorHex: { 0x007AFF },
            store: store,
            coordinator: WidgetReloadCoordinator(reloader: reloads, sleep: { await timer.sleep(for: $0) })
        )
        writer.regenerate()
        #expect(reloads.callCount == 0)

        writer.regenerateAndReloadNow()

        #expect(reloads.callCount == 1)
    }

    private static func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        AcademicCalendar.calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    @Test func daysOutsideTheTermAreQuiet() {
        let calendar = AcademicCalendar(
            revision: 1,
            terms: [
                SemesterTerm(code: "1151", start: Self.day(2026, 9, 14), end: Self.day(2027, 1, 8)),
                SemesterTerm(code: "1152", start: Self.day(2027, 2, 22), end: Self.day(2027, 6, 18)),
            ],
            holidays: [
                Holiday(
                    id: 1, nameZh: "國慶日", nameEn: "National Day",
                    start: Self.day(2026, 10, 10), end: Self.day(2026, 10, 10)
                ),
            ]
        )

        let keys = WidgetSnapshotWriter.quietDayKeys(
            calendar: calendar, semester: "1151", optedIn: [], now: Self.day(2026, 9, 1).addingTimeInterval(9 * 3600)
        )

        #expect(keys.contains("2026-09-01"), "today, before the term begins")
        #expect(keys.contains("2026-09-13"), "the day before the term begins")
        #expect(!keys.contains("2026-09-14"), "the term's first day")
        #expect(keys.contains("2026-10-10"), "a holiday in the term")
        #expect(!keys.contains("2027-01-08"), "the term's last day")
        #expect(keys.contains("2027-01-09"), "between terms")
        #expect(keys.contains("2027-02-21"), "the day before the next term")
        #expect(keys.contains("2027-02-22"), "the next term's first day, which has other classes")
        #expect(keys.contains("2027-06-19"), "after the last published term")

        let unpublished = WidgetSnapshotWriter.quietDayKeys(
            calendar: calendar, semester: "115H", optedIn: [], now: Self.day(2026, 9, 1)
        )
        #expect(!unpublished.contains("2026-09-14") && !unpublished.contains("2027-02-22"))
    }

    @Test func daysOutsideTheTermStopAYearAndAWeekOut() {
        let ended = AcademicCalendar(
            revision: 1,
            terms: [SemesterTerm(code: "1142", start: Self.day(2026, 2, 16), end: Self.day(2026, 6, 19))],
            holidays: []
        )
        let now = Self.day(2026, 10, 13).addingTimeInterval(9 * 3600)

        let keys = WidgetSnapshotWriter.quietDayKeys(calendar: ended, semester: "1142", optedIn: [], now: now)

        #expect(keys.count == 373)
        #expect(keys.min() == "2026-10-13")
        #expect(keys.max() == "2027-10-20")
        #expect(WidgetSnapshotWriter.quietDayKeys(calendar: .empty, semester: "1142", optedIn: [], now: now).isEmpty)
    }

    @Test func aYearOldSnapshotOffersNoClassAfterTheTerm() throws {
        let written = Self.day(2026, 10, 13).addingTimeInterval(9 * 3600)
        let lastDay = try #require(AcademicCalendar.calendar.date(byAdding: .day, value: 365, to: written))
        let calendar = AcademicCalendar(
            revision: 1,
            terms: [
                SemesterTerm(
                    code: "1161", start: Self.day(2027, 9, 13), end: AcademicCalendar.startOfDay(lastDay)
                ),
            ],
            holidays: []
        )
        let everyDay = SDCourse(
            courseNo: "TEST100",
            courseName: "Test",
            schedule: Dictionary(uniqueKeysWithValues: (1...7).map { ($0, ["3", "4"]) })
        )
        let snapshot = WidgetSnapshotBuilder.build(.init(
            courses: [everyDay],
            customNames: [:],
            colorMap: [:],
            isLoggedIn: true,
            accentColorHex: 0x007AFF,
            now: written,
            quietDayKeys: WidgetSnapshotWriter.quietDayKeys(calendar: calendar, semester: "1161", optedIn: [], now: written)
        ))

        let evening = lastDay.addingTimeInterval(11 * 3600)
        #expect(WidgetTimelineDerivation.derive(snapshot: snapshot, at: evening) == .noMoreClasses)
    }

    @Test func betweenTermsOnlyTheNextTermsClassTableOffersAClass() {
        let calendar = AcademicCalendar(
            revision: 1,
            terms: [
                SemesterTerm(code: "1151", start: Self.day(2026, 9, 14), end: Self.day(2027, 1, 8)),
                SemesterTerm(code: "1152", start: Self.day(2027, 2, 22), end: Self.day(2027, 6, 18)),
            ],
            holidays: []
        )
        let now = Self.day(2027, 2, 18).addingTimeInterval(10 * 3600 + 40 * 60)
        func derived(from semester: String) -> WidgetDerivedState {
            let snapshot = WidgetSnapshotBuilder.build(.init(
                courses: [
                    SDCourse(courseNo: "THU100", courseName: "Thursday", schedule: [4: ["3", "4"]]),
                    SDCourse(courseNo: "MON100", courseName: "Monday", schedule: [1: ["3", "4"]]),
                ],
                customNames: [:],
                colorMap: [:],
                isLoggedIn: true,
                accentColorHex: 0x007AFF,
                now: now,
                quietDayKeys: WidgetSnapshotWriter.quietDayKeys(calendar: calendar, semester: semester, optedIn: [], now: now)
            ))
            return WidgetTimelineDerivation.derive(snapshot: snapshot, at: now)
        }

        #expect(derived(from: "1151") == .noMoreClasses)
        let derived = derived(from: "1152")
        if case .tomorrowFirst(let info) = derived {
            #expect(info.course.courseNo == "MON100")
            #expect(info.startTime == "10:20")
            #expect(info.day == .later(weekday: 1))
        } else {
            Issue.record("Expected the next term's first class, got \(derived)")
        }
    }

    @Test func aYearOldWatchPayloadOffersNoClassAfterTheTerm() throws {
        let written = Self.day(2026, 10, 13).addingTimeInterval(9 * 3600)
        let lastDay = try #require(AcademicCalendar.calendar.date(byAdding: .day, value: 365, to: written))
        let calendar = AcademicCalendar(
            revision: 1,
            terms: [
                SemesterTerm(
                    code: "1161", start: Self.day(2027, 9, 13), end: AcademicCalendar.startOfDay(lastDay)
                ),
            ],
            holidays: []
        )
        let everyDay = SDCourse(
            courseNo: "TEST100",
            courseName: "Test",
            schedule: Dictionary(uniqueKeysWithValues: (1...7).map { ($0, ["3", "4"]) })
        )
        let payload = WatchPayloadEncoder.encode(
            courses: [everyDay], customNames: [:], accentHex: "#FF8800", syncedAt: written,
            loggedIn: true, languageTag: nil, visualPreset: .default,
            quietDays: WidgetSnapshotWriter.quietDayKeys(calendar: calendar, semester: "1161", optedIn: [], now: written)
        )

        let evening = lastDay.addingTimeInterval(11 * 3600)
        let eveningBefore = try #require(AcademicCalendar.calendar.date(byAdding: .day, value: -1, to: evening))
        let before = NextClassResolver.resolve(courses: payload.courses, now: eveningBefore, quietDays: payload.quietDays)
        #expect(before.next != nil)
        #expect(before.nextDay == .tomorrow)
        let last = NextClassResolver.resolve(courses: payload.courses, now: evening, quietDays: payload.quietDays)
        #expect(last.next == nil)
    }

    /// Behind the lock screen the caches cannot be opened and read as empty, so a write then would
    /// leave the widgets showing no classes until the next one.
    @Test func aLockedPhoneKeepsTheLastSnapshot() {
        let suite = "WidgetSnapshotWriterTests.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let store = WidgetSnapshotStore(appGroupIdentifier: suite)
        let writer = WidgetSnapshotWriter(
            isLoggedIn: { true },
            accentColorHex: { 0x007AFF },
            store: store,
            coordinator: WidgetReloadCoordinator(reloader: NoReload()),
            isProtectedDataAvailable: { false }
        )

        writer.regenerate()

        #expect(store.readSnapshot() == nil)
    }

    @Test func aForcedReloadAskedForBehindTheLockScreenComesAtTheUnlock() throws {
        let suite = "WidgetSnapshotWriterTests.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let store = WidgetSnapshotStore(appGroupIdentifier: suite)
        let coordinator = WidgetReloadCoordinator(reloader: NoReload())
        let screen = Screen()
        let writer = WidgetSnapshotWriter(
            isLoggedIn: { true },
            accentColorHex: { 0x007AFF },
            store: store,
            coordinator: coordinator,
            isProtectedDataAvailable: { screen.isUnlocked }
        )
        writer.regenerate()
        let reload = try #require(coordinator.pendingTask)

        screen.isUnlocked = false
        writer.regenerate(forceReload: true)
        screen.isUnlocked = true
        writer.regenerate()

        #expect(coordinator.pendingTask != reload)
    }
}
