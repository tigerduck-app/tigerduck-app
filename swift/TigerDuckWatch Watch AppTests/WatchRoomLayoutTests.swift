import Foundation
import SwiftUI
import Testing
@testable import TigerDuckWatch_Watch_App
import TigerDuckCore

@MainActor
struct WatchRoomLayoutTests {

    private let magenta = (red: 255, green: 0, blue: 255)
    private let longName = "Advanced Topics in Data Structures and Algorithms"
    private let en = AppLanguage(tag: "en")

    private func course(name: String, room: String, start: String = "10:20", end: String = "12:10") -> WatchCourse {
        WatchCourse(
            id: "A", courseNo: "A", name: name, teacher: "", classroom: room, colorHex: "#FF00FF",
            weekday: 1, startHHmm: start, endHHmm: end, periodLabel: "3-4"
        )
    }

    private var notBegun: ClosedRange<Date> {
        Date().addingTimeInterval(3_600)...Date().addingTimeInterval(3_600 + 110 * 60)
    }

    private func entry(current: WatchCourse? = nil, next: WatchCourse? = nil, day: NextClassResolver.Day = .today) -> NextClassEntry {
        NextClassEntry(
            date: Date(), current: current, next: next, nextDay: day, currentSpan: current == nil ? nil : notBegun,
            accentHex: "#FF8800", languageTag: "en", relevance: nil
        )
    }

    private func drawsWhole(_ view: some View, width: CGFloat, height: CGFloat, at location: SourceLocation = #_sourceLocation) throws {
        let head = try #require(renderOnWatch(view, width: width, height: height, truncation: .head))
        let tail = try #require(renderOnWatch(view, width: width, height: height, truncation: .tail))
        #expect(rgbaBytes(head) == rgbaBytes(tail), sourceLocation: location)
    }

    /// The height is measured without a limit, as a line cut by the frame looks the same either way.
    private func showsRoomWhole(
        _ course: WatchCourse, width: CGFloat, height: CGFloat, at location: SourceLocation = #_sourceLocation,
        @ViewBuilder in view: (WatchCourse) -> some View
    ) throws {
        try drawsWhole(view(course), width: width, height: height, at: location)
        let another = self.course(
            name: course.name, room: String(course.classroom.reversed()), start: course.startHHmm, end: course.endHHmm
        )
        let shown = try #require(renderOnWatch(view(course), width: width, height: height))
        let other = try #require(renderOnWatch(view(another), width: width, height: height))
        #expect(rgbaBytes(shown) != rgbaBytes(other), "the room is not drawn", sourceLocation: location)
        let unlimited = try #require(renderOnWatch(view(course), width: width, height: nil))
        #expect(CGFloat(unlimited.height) / 2 <= height, "\(unlimited.height / 2) pt high", sourceLocation: location)
    }

    private static let rooms = ["RB-708C4", "TR-310-1, TR-310-2", "IB-1005 階梯教室", "華夏聚鈺樓國際會議廳"]
    /// The rectangular family on 40 and 46 mm:
    /// https://developer.apple.com/design/human-interface-guidelines/live-activities
    private static let faces = [CGSize(width: 152, height: 69.5), CGSize(width: 194, height: 80.5)]

    @Test(arguments: rooms, faces)
    func aRoomIsShownWholeOnTheRectangular(room: String, face: CGSize) throws {
        let course = course(name: "Networks", room: room, start: "09:10", end: "12:00")
        try showsRoomWhole(course, width: face.width, height: face.height) { RectangularView(entry: entry(next: $0)) }
        try showsRoomWhole(course, width: face.width, height: face.height) { RectangularView(entry: entry(current: $0)) }
    }

    /// A page card on 40 and 46 mm; a list row is 8 pt narrower.
    @Test(arguments: rooms, [146, 192] as [CGFloat])
    func aRoomIsShownWholeOnThePages(room: String, width: CGFloat) throws {
        let course = course(name: "Networks", room: room)
        let policy = WatchVisualStylePolicy(preset: .default)
        try showsRoomWhole(course, width: width, height: 150) {
            ClassCard(course: $0, span: nil, caption: "Next", policy: policy, language: en)
        }
        try showsRoomWhole(course, width: width, height: 150) {
            ClassCard(course: $0, span: notBegun, caption: nil, policy: policy, language: en)
        }
        try showsRoomWhole(course, width: width - 8, height: 80) { TodayRow(course: $0, policy: policy, language: en) }
    }

    @Test func aLongNameWithoutARoomTakesTwoLines() throws {
        let course = course(name: longName, room: "")
        let policy = WatchVisualStylePolicy(preset: .iosInspired)
        try drawsWhole(RectangularView(entry: entry(next: course)), width: Self.faces[0].width, height: Self.faces[0].height)
        try drawsWhole(ClassCard(course: course, span: nil, caption: nil, policy: policy, language: en), width: 146, height: 150)
        let shorter = self.course(name: "Data Structures and Algorithms", room: "")
        try drawsWhole(TodayRow(course: shorter, policy: policy, language: en), width: 138, height: 80)
    }

    @Test func aChangedRoomIsShownWholeBesideItsMark() throws {
        let moved = WatchCourse(
            id: "A", courseNo: "A", name: "Networks", teacher: "", classroom: "RB-708C4", colorHex: "#FF00FF",
            weekday: 1, startHHmm: "10:20", endHHmm: "12:10", periodLabel: "3-4",
            dayChange: WatchCourseChange(cancelled: false, room: "RB-708C4")
        )
        try drawsWhole(RectangularView(entry: entry(next: moved)), width: Self.faces[0].width, height: Self.faces[0].height)
        try drawsWhole(TodayRow(course: moved, policy: WatchVisualStylePolicy(preset: .iosInspired), language: en), width: 138, height: 80)
    }

    // The corner is left out: ImageRenderer draws it flat, and on the face the system lays the
    // curved room out and can clip a long one, which the view can only shrink to half size.
    @Test(arguments: rooms)
    func theCircularShowsARoomWhole(room: String) throws {
        try showsRoomWhole(course(name: longName, room: room), width: 50, height: 50) { CircularView(entry: entry(current: $0)) }
    }

    /// 144 pt is the countdown's width in a page card on a 176 pt wide 41 mm screen; 171.5 and 193 pt
    /// are the rectangular family's width on 41 mm and on 45 and 49 mm:
    /// https://developer.apple.com/design/human-interface-guidelines/complications
    @Test(arguments: [144, 171.5, 193] as [CGFloat])
    func aThreeHourClassStillLeavesRoomForTheBarAndTheWholeCountdown(width: CGFloat) throws {
        let begun = Date().addingTimeInterval(-90 * 60)...Date().addingTimeInterval(90 * 60)
        let row = try #require(renderOnWatch(ClassCountdown(span: begun, tint: Color(red: 1, green: 0, blue: 1)), width: width, height: 20))
        #expect(inkCount(row, near: magenta) > 200)
        let threeHours = Date().addingTimeInterval(3_600)...Date().addingTimeInterval(3_600 + 3 * 3_600)
        try drawsWhole(ClassCountdown(span: threeHours, tint: .orange), width: width, height: 20)
    }

    private func reads(_ remaining: TimeInterval, as expected: String) throws {
        let started = Date(timeIntervalSince1970: 1_700_000_000)
        let interval = started...started.addingTimeInterval(3 * 3_600)
        let font = Font.footnote.weight(.semibold).monospacedDigit()
        // A paused countdown shows the pause's distance from the interval's start, as in the example at
        // https://developer.apple.com/documentation/swiftui/text/init(timerinterval:pausetime:countsdown:showshours:)
        let timer = ClassCountdown.timer(interval, pausedAt: interval.lowerBound.addingTimeInterval(remaining)).font(font)
        let shown = try #require(renderOnWatch(timer, width: 80, height: 20))
        let written = try #require(renderOnWatch(Text(expected).font(font), width: 80, height: 20))
        #expect(rgbaBytes(shown) == rgbaBytes(written), "\(remaining) s left reads \(expected)")
    }

    @Test func theCountdownShowsHoursFromAnHourLeft() throws {
        try reads(3 * 3_600, as: "3:00:00")
        try reads(3_600, as: "1:00:00")
        try reads(3_599, as: "59:59")
    }
}
