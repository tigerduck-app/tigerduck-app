import Defaults
import Foundation
import Testing
import TigerDuckCore

@testable import TigerDuck

@MainActor
@Suite("Academic calendar store")
struct AcademicCalendarStoreTests {

    private static func day(_ text: String) -> Date {
        TaipeiTime.day(fromKey: text)!
    }

    @Test("changing the endpoint drops the previous backend's calendar and ETag")
    func endpointChangeForgetsCalendar() {
        let savedCache = Defaults[.academicCalendarCache]
        let savedTag = Defaults[.academicCalendarETag]
        defer {
            Defaults[.academicCalendarCache] = savedCache
            Defaults[.academicCalendarETag] = savedTag
        }

        let calendar = AcademicCalendar(
            revision: 7,
            terms: [],
            holidays: [
                Holiday(
                    id: 1,
                    nameZh: "中秋節",
                    nameEn: "Mid-Autumn Festival",
                    start: Self.day("2026-09-25"),
                    end: Self.day("2026-09-25")
                )
            ]
        )
        Defaults[.academicCalendarCache] = try! JSONEncoder().encode(calendar)
        Defaults[.academicCalendarETag] = "W/\"rev-7\""

        let store = AcademicCalendarStore()
        #expect(store.calendar.revision == 7)

        store.forgetCachedCalendar()

        #expect(store.calendar == .empty)
        #expect(Defaults[.academicCalendarETag].isEmpty)
        #expect(Defaults[.academicCalendarCache].isEmpty)
    }

    @Test("the cached calendar follows each newly stored calendar")
    func cachedFollowsStoredData() throws {
        let savedCache = Defaults[.academicCalendarCache]
        defer { Defaults[.academicCalendarCache] = savedCache }

        let first = AcademicCalendar(revision: 1, terms: [], holidays: [])
        let second = AcademicCalendar(
            revision: 2,
            terms: [SemesterTerm(code: "1151", start: Self.day("2026-09-07"), end: Self.day("2027-01-17"))],
            holidays: []
        )
        Defaults[.academicCalendarCache] = try JSONEncoder().encode(first)
        #expect(AcademicCalendar.cached == first)
        #expect(AcademicCalendar.cached == first)

        Defaults[.academicCalendarCache] = try JSONEncoder().encode(second)
        #expect(AcademicCalendar.cached == second)

        Defaults[.academicCalendarCache] = Data()
        #expect(AcademicCalendar.cached == .empty)
    }

    private static func withCleanHolidayDefaults(_ body: () async throws -> Void) async rethrows {
        try await withExclusiveRealDefaults {
            let saved = (
                Defaults[.holidayNotifyOverrides], Defaults[.holidayOverridesAwaitingUpload],
                Defaults[.holidayOverrideEditClocks], Defaults[.holidayOverrideEditFloors]
            )
            defer {
                Defaults[.holidayNotifyOverrides, for: testSignIn] = saved.0
                Defaults[.holidayOverridesAwaitingUpload, for: testSignIn] = saved.1
                Defaults[.holidayOverrideEditClocks, for: testSignIn] = saved.2
                Defaults[.holidayOverrideEditFloors, for: testSignIn] = saved.3
            }
            Defaults[.holidayNotifyOverrides, for: testSignIn] = []
            Defaults[.holidayOverridesAwaitingUpload, for: testSignIn] = []
            Defaults[.holidayOverrideEditClocks, for: testSignIn] = [:]
            Defaults[.holidayOverrideEditFloors, for: testSignIn] = [:]
            try await body()
        }
    }

    @Test("a sync snapshot arriving mid-upload does not overwrite the local set")
    func syncedOverridesDeferToPendingUpload() async {
        await Self.withCleanHolidayDefaults {
            let store = AcademicCalendarStore()
            store.applySyncedOverrides([1, 2], fetchedAt: Date(), for: testSignIn)
            #expect(Set(Defaults[.holidayNotifyOverrides]) == [1, 2])

            store.setNotify(true, forHoliday: 9, for: testSignIn)
            store.beginHolidayUpload()
            store.applySyncedOverrides([1, 2], fetchedAt: Date().addingTimeInterval(1), for: testSignIn)
            #expect(Set(Defaults[.holidayNotifyOverrides]) == [1, 2, 9])

            store.endHolidayUpload()
            store.applySyncedOverrides([1, 2, 9], fetchedAt: Date().addingTimeInterval(1), for: testSignIn)
            #expect(Set(Defaults[.holidayNotifyOverrides]) == [1, 2, 9])
        }
    }

    @Test("a snapshot that matches the local set reports no change, so the sync posts none")
    func unchangedSnapshotReportsNoChange() async {
        await Self.withCleanHolidayDefaults {
            let store = AcademicCalendarStore()
            #expect(store.applySyncedOverrides([1, 2], fetchedAt: Date(), for: testSignIn))
            #expect(!store.applySyncedOverrides([2, 1], fetchedAt: Date().addingTimeInterval(1), for: testSignIn))
            #expect(Set(Defaults[.holidayNotifyOverrides]) == [1, 2])
        }
    }

    @Test("a snapshot older than the local edit is ignored even once the upload lands")
    func staleSnapshotIgnoredAfterUpload() async {
        await Self.withCleanHolidayDefaults {
            let store = AcademicCalendarStore()
            let fetchedBeforeTap = Date()
            store.applySyncedOverrides([1], fetchedAt: fetchedBeforeTap, for: testSignIn)
            #expect(Set(Defaults[.holidayNotifyOverrides]) == [1])

            store.setNotify(true, forHoliday: 9, for: testSignIn)
            store.beginHolidayUpload()
            store.endHolidayUpload()

            store.applySyncedOverrides([1], fetchedAt: fetchedBeforeTap, for: testSignIn)
            #expect(Set(Defaults[.holidayNotifyOverrides]) == [1, 9])
        }
    }

    @Test("a toggle the server never acknowledged outlives the sync snapshot")
    func unacknowledgedToggleSurvivesSync() async {
        await Self.withCleanHolidayDefaults {
            let store = AcademicCalendarStore()
            store.applySyncedOverrides([1, 5], fetchedAt: Date(), for: testSignIn)
            #expect(Set(Defaults[.holidayNotifyOverrides]) == [1, 5])

            store.setNotify(true, forHoliday: 9, for: testSignIn)
            store.setHolidayAcknowledged(false, holidayID: 9, for: testSignIn)
            store.setNotify(false, forHoliday: 5, for: testSignIn)
            store.setHolidayAcknowledged(false, holidayID: 5, for: testSignIn)

            store.applySyncedOverrides([1, 5], fetchedAt: Date().addingTimeInterval(1), for: testSignIn)
            #expect(Set(Defaults[.holidayNotifyOverrides]) == [1, 9])

            store.setHolidayAcknowledged(true, holidayID: 9, for: testSignIn)
            store.setHolidayAcknowledged(true, holidayID: 5, for: testSignIn)
            store.applySyncedOverrides([1, 5], fetchedAt: Date().addingTimeInterval(2), for: testSignIn)
            #expect(Set(Defaults[.holidayNotifyOverrides]) == [1, 5])
        }
    }

    @Test("a toggle still uploading when the sync's fetch began outlives that snapshot, though its upload lands first")
    func toggleUploadingAtTheFetchOutlivesTheSnapshot() async {
        await Self.withCleanHolidayDefaults {
            let store = AcademicCalendarStore()
            store.setNotify(true, forHoliday: 9, for: testSignIn)
            store.setHolidayAcknowledged(false, holidayID: 9, for: testSignIn)
            store.beginHolidayUpload()
            let uploadingAtFetch = store.unacknowledgedHolidayIDs
            let fetchedAt = Date().addingTimeInterval(1)
            store.setHolidayAcknowledged(true, holidayID: 9, for: testSignIn)
            store.endHolidayUpload()

            store.applySyncedOverrides([1], fetchedAt: fetchedAt, holding: uploadingAtFetch, for: testSignIn)

            #expect(Set(Defaults[.holidayNotifyOverrides]) == [1, 9])
        }
    }

    @Test("a pull that replaces a holiday setting drops its edit time, and one it leaves keeps it")
    func pullDropsTheEditTimeOfAReplacedSetting() async {
        await Self.withCleanHolidayDefaults {
            let store = AcademicCalendarStore()
            store.setNotify(true, forHoliday: 9, for: testSignIn)
            store.setNotify(true, forHoliday: 5, for: testSignIn)

            #expect(store.applySyncedOverrides([5], fetchedAt: Date().addingTimeInterval(1), for: testSignIn))

            #expect(store.holidayEdit(9).notify == false)
            #expect(store.holidayEdit(9).madeAt == nil)
            #expect(store.holidayEdit(5).madeAt != nil)
        }
    }

    @Test("the end of a send made in a sign-in that has ended raises no floor of a holiday setting")
    func aSendOfAnEndedSignInRaisesNoHolidayFloor() async {
        await Self.withCleanHolidayDefaults {
            let store = AcademicCalendarStore()
            store.setNotify(true, forHoliday: 9, for: testSignIn)
            let key = PushAPIClient.holidayKey(9)
            let span = (edit: EditTime(wall: .distantPast), start: EditTime(wall: .distantPast), end: EditTime(wall: .distantFuture))

            store.raiseHolidayEditFloor(onSendOf: key, span, for: endedTestSignIn)
            #expect(store.holidayEditFloor(9) == nil)

            store.raiseHolidayEditFloor(onSendOf: key, span, for: testSignIn)
            #expect(store.holidayEditFloor(9) == span.end)
        }
    }

    @Test("logging out leaves no holiday state for the next account")
    func forgetHolidayOverridesClearsBothSets() async {
        await Self.withCleanHolidayDefaults {
            let store = AcademicCalendarStore()
            store.setNotify(true, forHoliday: 9, for: testSignIn)
            store.setHolidayAcknowledged(false, holidayID: 9, for: testSignIn)
            #expect(Set(Defaults[.holidayNotifyOverrides]) == [9])
            #expect(store.unacknowledgedHolidayIDs == [9])

            store.forgetHolidayOverrides()

            #expect(Defaults[.holidayNotifyOverrides].isEmpty)
            #expect(store.unacknowledgedHolidayIDs.isEmpty)
            #expect(store.holidayEdit(9).madeAt == nil)
            store.applySyncedOverrides([2], fetchedAt: Date.distantPast.addingTimeInterval(1), for: testSignIn)
            #expect(Set(Defaults[.holidayNotifyOverrides]) == [2])
        }
    }

    @Test("the pending count never goes negative")
    func pendingCountFloors() async {
        await Self.withCleanHolidayDefaults {
            let store = AcademicCalendarStore()
            store.endHolidayUpload()
            store.endHolidayUpload()
            store.applySyncedOverrides([4], fetchedAt: Date(), for: testSignIn)
            #expect(Set(Defaults[.holidayNotifyOverrides]) == [4])
        }
    }

    @Test("every day of a multi-day holiday suppresses classes")
    func multiDayHolidaySuppressesThroughout() {
        let calendar = AcademicCalendar(
            revision: 1,
            terms: [],
            holidays: [
                Holiday(
                    id: 3,
                    nameZh: "春節",
                    nameEn: "Lunar New Year",
                    start: Self.day("2027-02-05"),
                    end: Self.day("2027-02-09")
                )
            ]
        )
        for date in ["2027-02-05", "2027-02-07", "2027-02-09"] {
            #expect(calendar.suppressesClasses(on: Self.day(date), optedIn: []))
        }
        #expect(!calendar.suppressesClasses(on: Self.day("2027-02-10"), optedIn: []))
        #expect(!calendar.suppressesClasses(on: Self.day("2027-02-07"), optedIn: [3]))
    }

    @Test("a multi-day holiday is a calendar event on each of its days, each toggling the one holiday")
    func multiDayHolidayIsAnEventEachDay() {
        let calendar = AcademicCalendar(
            revision: 1,
            terms: [],
            holidays: [
                Holiday(
                    id: 21,
                    nameZh: "颱風假",
                    nameEn: "Typhoon Day Off",
                    start: Self.day("2026-10-23"),
                    end: Self.day("2026-10-24")
                )
            ]
        )
        let events = calendar.calendarEvents()
        #expect(events.map(\.date) == [Self.day("2026-10-23"), Self.day("2026-10-24")])
        #expect(Set(events.map(\.eventId)).count == 2)
        #expect(events.map { AcademicCalendar.holidayID(for: $0) } == [21, 21])
    }
}
