#if os(iOS)
import Foundation
import SwiftUI
import Testing
import TigerDuckCore
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct ClassAnswerTests {
    private typealias Fixtures = WidgetFixtures

    private static func answer(
        _ now: Date, _ tag: String, courses: [SnapshotCourse] = Fixtures.week()
    ) -> ClassAnswer {
        ClassAnswer(snapshot: Fixtures.snapshot(courses: courses), now: now, language: AppLanguage(tag: tag))
    }

    private static func later(_ days: Int, _ date: Date) throws -> Date {
        try #require(TaipeiTime.calendar.date(byAdding: .day, value: days, to: date))
    }

    @Test("the next class is said with its time, or its day too when it is not today")
    func next() throws {
        #expect(Self.answer(Fixtures.wednesday(13, 0), "en").next == "13:20, 計算機網路概論, IB-505")
        #expect(Self.answer(Fixtures.wednesday(13, 0), "zh-Hant").next == "13:20，計算機網路概論，IB-505")
        #expect(Self.answer(Fixtures.wednesday(20, 0), "en").next == "Tomorrow 08:10, 線性代數, RB-105")
        #expect(Self.answer(Fixtures.wednesday(20, 0), "zh-Hant").next == "明天 08:10，線性代數，RB-105")
        #expect(Self.answer(try Self.later(2, Fixtures.wednesday(20, 0)), "en").next == "Mon 08:10, 機率與統計, TR-511")
    }

    @Test("a running class is said with its end")
    func running() {
        #expect(Self.answer(Fixtures.wednesday(10, 30), "en").next == "In class, 資料結構與演算法, TR-412, until 12:10")
        #expect(Self.answer(Fixtures.wednesday(10, 30), "zh-Hant").next == "上課中，資料結構與演算法，TR-412，12:10 下課")
    }

    @Test("a day is said as its count and first time, one class as itself, and a cancelled class is left out")
    func day() throws {
        let wednesday = Fixtures.wednesday(7, 0)
        #expect(Self.answer(wednesday, "en").classes(on: wednesday) == "5 classes, the first at 08:10")
        #expect(Self.answer(wednesday, "zh-Hant").classes(on: wednesday) == "5 堂課，第一堂 08:10")
        #expect(Self.answer(wednesday, "zh-Hant").classes(on: try Self.later(3, wednesday)) == "沒有課")

        let cancelled = SnapshotCourseChange(
            day: "2026-11-11", periods: ["1", "2"], cancelled: true, room: nil, start: nil, end: nil
        )
        let courses = [
            SnapshotCourse(
                courseNo: "MA2001", displayName: "工程數學", classroom: "EE-301", schedule: [3: ["1", "2"]], colorHex: 0,
                changes: [cancelled], meetingChanges: [cancelled]
            ),
            Fixtures.course("PE1001", "體育", "", [3: ["8"]], 0),
        ]
        #expect(Self.answer(wednesday, "en", courses: courses).classes(on: wednesday) == "15:30, 體育")
    }

    @Test("before the first unlock, without a class table and signed out there is no answer")
    func failures() {
        let suite = "ClassAnswerTests.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let store = WidgetSnapshotStore(appGroupIdentifier: suite)
        func current(readsBack: Bool = true) throws -> ClassAnswer {
            try ClassAnswer.current(store: { store }, storedDataReadsBack: readsBack, now: Fixtures.wednesday(13, 0))
        }
        #expect(throws: ClassAnswer.Failure.noClassTable) { try current() }
        store.writeSnapshot(Fixtures.snapshot(isLoggedIn: false))
        #expect(throws: ClassAnswer.Failure.notSignedIn) { try current() }
        store.writeSnapshot(Fixtures.snapshot())
        #expect(throws: ClassAnswer.Failure.lockedSinceRestart) { try current(readsBack: false) }
        #expect(throws: Never.self) { try current() }
    }

    @Test("a day's picture lists every class")
    func dayPicture() async throws {
        try await withAccessibilityAutomation {
            let now = Fixtures.wednesday(13, 0)
            let view = ClassAnswerView(answer: Self.answer(now, "zh-Hant"), content: .day(now, title: nil))
            let window = try WidgetLayoutTests.Host.show(view, size: CGSize(width: 360, height: 420), margins: 0)
            defer { window.isHidden = true }
            let shown = try await WidgetLayoutTests.Host.texts(in: window, waitingFor: "AU-105")
            for room in ["EE-301", "TR-412", "IB-505", "GY-201", "AU-105"] {
                #expect(shown.contains { $0.contains(room) }, "\(room)")
            }
        }
    }

    @Test("every phrase ships in Chinese and English and names the app", arguments: ["en", "zh-Hant"])
    func phrases(localization: String) throws {
        let path = Bundle.main.path(forResource: "AppShortcuts", ofType: "strings", inDirectory: nil, forLocalization: localization)
        let phrases = try #require(path.flatMap { NSDictionary(contentsOfFile: $0) as? [String: String] })
        #expect(phrases.count == 6)
        #expect(phrases.values.allSatisfy { $0.contains("${applicationName}") })
        #expect(Set(phrases.values).count == 6)
    }
}
#endif
