import Foundation
import SwiftUI
import Testing
@testable import TigerDuckWatch_Watch_App
import TigerDuckCore
import WidgetKit

@MainActor
struct NowNextRoomAndRangeTests {

    private let longName = "資料結構與演算法專題研究與實作"
    private let longRoom = "IB-1005 階梯教室"

    private func course(name: String = "資料結構與演算法", room: String = "TR-412") -> WatchCourse {
        WatchCourse(
            id: "A", courseNo: "A", name: name, teacher: "", classroom: room, colorHex: "#4ECDC4",
            weekday: 1, startHHmm: "10:20", endHHmm: "12:10", periodLabel: "3-4"
        )
    }

    private func entry(
        current: WatchCourse? = nil, next: WatchCourse? = nil, day: NextClassResolver.Day = .today, languageTag: String? = nil
    ) -> NextClassEntry {
        NextClassEntry(
            date: Date(), current: current, next: next, nextDay: day, currentSpan: nil,
            accentHex: "#FF8800", languageTag: languageTag, relevance: nil
        )
    }

    private func mondayAt(_ hhmm: String) -> Date {
        let parts = hhmm.split(separator: ":").compactMap { Int($0) }
        return TaipeiTime.calendar.date(from: DateComponents(year: 2026, month: 5, day: 11, hour: parts[0], minute: parts[1]))!
    }

    private let zh = AppLanguage(tag: "zh-Hant")

    @Test func thePageIsNamedAfterTheClassItLeadsWith() {
        func title(_ hhmm: String, _ courses: [WatchCourse]) -> String {
            NextClassResolver.resolve(courses: courses, now: mondayAt(hhmm)).pageTitle(in: zh)
        }
        #expect(title("11:00", [course()]) == "上課中")
        #expect(title("09:00", [course()]) == "下一堂")
        #expect(title("11:00", []) == "現在動態")
    }

    @Test func voiceOverHearsTheRoomAndTheRangeOnTheCornerAndCircular() throws {
        #expect(entry(current: course(), languageTag: "zh-Hant").spokenSummary == "TR-412, 10:20 至 12:10")
        #expect(entry(next: course(), day: .tomorrow, languageTag: "zh-Hant").spokenSummary == "TR-412, 明天 10:20 至 12:10")
        let none = try localizedValue("watch_no_upcoming_classes", in: "zh-Hant")
        #expect(entry(languageTag: "zh-Hant").spokenSummary == none)
    }

    @Test func theInlineComplicationShowsOnlyTheRoom() {
        #expect(InlineView(entry: entry(current: course())).text == "TR-412")
        #expect(InlineView(entry: entry(next: course())).text == "TR-412 · 10:20")
    }

    @Test func theRoomStaysWholeWhenTheNameIsLong() {
        #expect(InlineView(entry: entry(current: course(name: longName, room: longRoom))).text == longRoom)
    }

    @Test func aClassWithoutARoomIsNamedInstead() {
        #expect(InlineView(entry: entry(current: course(room: ""))).text == "資料結構與演算法")
        #expect(CircularView.lines(of: course(room: "")).texts == ["資料結構與演算法"])
    }

    @Test(arguments: [
        ("TR-310-1", ["TR", "310-1"], true), ("TR-310-1, TR-310-2", ["TR-310-1", "TR-310-2"], false),
        ("IB-1005 階梯教室", ["IB-1005 階梯教室"], false), ("IB-1005 Hall", ["IB-1005 Hall"], false), ("體育館", ["體育館"], false),
    ])
    func theCircularPutsABuildingOverItsNumber(room: String, texts: [String], isCode: Bool) {
        let lines = CircularView.lines(of: course(room: room))
        #expect(lines.texts == texts)
        #expect(lines.isCode == isCode)
    }

    @Test func theComplicationsTellNoClassesFromNoSync() {
        func text(_ snapshot: WatchSnapshot?) -> String {
            let entries = NextClassProvider().timeline(for: snapshot, now: mondayAt("11:00")).entries
            return InlineView(entry: entries[0]).text
        }
        func snapshot(loggedIn: Bool) -> WatchSnapshot {
            WatchSnapshot(courses: [], accentHex: "#FF8800", syncedAtMs: 0, loggedIn: loggedIn, languageTag: "en")
        }
        #expect(text(nil) == String(localized: "watch_not_synced"))
        #expect(text(snapshot(loggedIn: false)) == "Not signed in")
        #expect(text(snapshot(loggedIn: true)) == "No classes")
    }

    @Test func theClassOnNowCarriesItsSpanForTheLiveProgress() {
        let on = NextClassResolver.resolve(courses: [course()], now: mondayAt("11:00"))
        #expect(on.currentSpan == mondayAt("10:20")...mondayAt("12:10"))
        let before = NextClassResolver.resolve(courses: [course()], now: mondayAt("09:00"))
        #expect(before.next?.id == "A")
        #expect(before.currentSpan == nil)
    }

    @Test func theCountdownReservesTheWidthOfItsLongestValue() {
        #expect(ClassCountdown(span: mondayAt("10:20")...mondayAt("10:25"), tint: .orange).widest == "0:00")
        #expect(ClassCountdown(span: mondayAt("10:20")...mondayAt("11:10"), tint: .orange).widest == "00:00")
        #expect(ClassCountdown(span: mondayAt("10:20")...mondayAt("11:19"), tint: .orange).widest == "00:00")
        #expect(ClassCountdown(span: mondayAt("10:20")...mondayAt("11:20"), tint: .orange).widest == "0:00:00")
        #expect(ClassCountdown(span: mondayAt("10:20")...mondayAt("12:10"), tint: .orange).widest == "0:00:00")
        #expect(ClassCountdown(span: mondayAt("10:20")...mondayAt("13:20"), tint: .orange).widest == "0:00:00")
    }
}
