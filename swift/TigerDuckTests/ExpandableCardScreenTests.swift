#if os(iOS)
import SwiftUI
import Testing
import TigerDuckCore
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct ExpandableCardScreenTests {
    typealias Copy = CopyToastScreenTests
    typealias Look = ClubScreensTests.Look

    static let short = "TR-313"
    static let long = Copy.longLocations[0]

    static func sheet(at location: String, onClubSheet: Bool) throws -> AnyView {
        onClubSheet
            ? AnyView(ClubActivityDetailSheet(club: try Copy.club(at: location), policy: Copy.policy))
            : AnyView(Copy.CourseSheet(course: Copy.course(classroom: location)))
    }

    static func label(_ location: String, onClubSheet: Bool) -> String {
        "\(onClubSheet ? Copy.clubLocation : Copy.courseLocation), \(location)"
    }

    static func frame(_ label: String, in window: UIWindow) async throws -> CGRect {
        try await Copy.element(label, in: window).accessibilityFrame
    }

    /// The frame once it has held still for a moment, the card's animation over.
    static func settledFrame(_ label: String, in window: UIWindow) async throws -> CGRect {
        var last = try await frame(label, in: window)
        for _ in 0..<20 {
            try await Task.sleep(for: .milliseconds(150))
            let now = try await frame(label, in: window)
            if now == last { return now }
            last = now
        }
        return last
    }

    static func tap(_ point: CGPoint, in window: UIWindow) async throws {
        window.makeKeyAndVisible()
        try await fingerTap(at: window.convert(point, from: window.screen.coordinateSpace), in: window)
    }

    static func center(_ frame: CGRect) -> CGPoint { CGPoint(x: frame.midX, y: frame.midY) }

    /// Points the card covers only while open: the gap before the time card, and just below the
    /// card. Accessibility frames can keep a value from the middle of the animation, so the test
    /// reads the drawn picture, where the light-mode card is white over the grey page.
    static func openOnlyPoints(of rest: CGRect, in window: UIWindow) -> [CGPoint] {
        [CGPoint(x: rest.maxX + 6, y: rest.minY + 14), CGPoint(x: rest.maxX - 10, y: rest.maxY + 6)]
            .map { window.convert($0, from: window.screen.coordinateSpace) }
    }

    /// Each poll draws the window, so a wait that fails takes ten times this on a slow runner.
    static let pictureWait = Duration.seconds(10)

    static func isOpen(_ rest: CGRect, in window: UIWindow) -> Bool {
        let picture = window.picture()
        return openOnlyPoints(of: rest, in: window).allSatisfy { (picture.brightness(at: $0) ?? 0) > 0.99 }
    }

    /// Dark pixels where the value of the row under the cards sits and an open two-line card
    /// reaches: none while the card is drawn over that row.
    static func rowInkUnderOpenCard(_ rest: CGRect, in window: UIWindow) -> Int {
        let picture = window.picture()
        let card = window.convert(rest, from: window.screen.coordinateSpace)
        let trailing = window.bounds.maxX - TigerDuckTheme.Spacing.lg
        let points = stride(from: trailing - 60, through: trailing - 20, by: 1).flatMap { x in
            stride(from: card.maxY + 16, through: card.maxY + 22, by: 1).map { CGPoint(x: x, y: $0) }
        }
        return points.filter { (picture.brightness(at: $0) ?? 1) < 0.5 }.count
    }

    static func isClosed(_ rest: CGRect, in window: UIWindow) -> Bool {
        let picture = window.picture()
        return openOnlyPoints(of: rest, in: window).allSatisfy { (picture.brightness(at: $0) ?? 1) < 0.98 }
    }

    @Test("a location cut short keeps its card as tall as one that fits", arguments: [false, true], ClubScreensTests.looks)
    func restingHeight(onClubSheet: Bool, look: Look) async throws {
        try await withAccessibilityAutomation {
            var heights: [CGFloat] = []
            for location in [Self.short, Self.long] {
                let window = try ClubScreensTests.show(try Self.sheet(at: location, onClubSheet: onClubSheet), look: look, height: 874)
                defer { window.isHidden = true }
                heights.append(try await Self.settledFrame(Self.label(location, onClubSheet: onClubSheet), in: window).height)
            }
            #expect(abs(heights[0] - heights[1]) < 0.5, "heights \(heights)")
        }
    }

    @Test(
        "a tap on a location cut short copies it and opens its card across the row; a tap on it or elsewhere closes it",
        arguments: [false, true], [false, true]
    )
    func opensAndCloses(onClubSheet: Bool, closesOnCard: Bool) async throws {
        try await withAccessibilityAutomation {
            let label = Self.label(Self.long, onClubSheet: onClubSheet)
            let window = try ClubScreensTests.show(
                try Self.sheet(at: Self.long, onClubSheet: onClubSheet), look: ClubScreensTests.looks[0], height: 874
            )
            defer { window.isHidden = true }
            UIPasteboard.general.string = "before"
            let rest = try await Self.settledFrame(label, in: window)
            #expect(Self.isClosed(rest, in: window))

            try await Copy.tap(try await Copy.element(label, in: window), in: window, until: Copy.locationCopied)
            #expect(UIPasteboard.general.string == Self.long)
            try await waitUntil(timeout: Self.pictureWait) { Self.isOpen(rest, in: window) }
            try await Task.sleep(for: .milliseconds(600))
            window.saveSnapshot(as: "location-card-open-\(onClubSheet ? "club" : "course")")
            #expect(Self.rowInkUnderOpenCard(rest, in: window) == 0)

            UIPasteboard.general.string = "after"
            let screen = window.convert(window.bounds, to: window.screen.coordinateSpace)
            let elsewhere = CGPoint(x: screen.midX, y: screen.maxY - 40)
            let openCenter = CGPoint(x: screen.midX, y: rest.midY)
            try await Self.tap(closesOnCard ? openCenter : elsewhere, in: window)
            try await waitUntil(timeout: Self.pictureWait) { Self.isClosed(rest, in: window) }
            try await Task.sleep(for: .milliseconds(600))
            #expect(Self.isClosed(rest, in: window))
            #expect(UIPasteboard.general.string == "after")

            if !onClubSheet {
                let instructor = try await Copy.element("\(Copy.instructorLabel), \(Copy.course().instructor)", in: window)
                try await Self.tap(Self.center(instructor.accessibilityFrame), in: window)
                try await waitUntil { UIPasteboard.general.string == Copy.course().instructor }
            }
        }
    }

    @Test("a tap on a location that fits copies it and leaves its card as it is")
    func fitsStays() async throws {
        try await withAccessibilityAutomation {
            let label = Self.label(Self.short, onClubSheet: true)
            let window = try ClubScreensTests.show(
                try Self.sheet(at: Self.short, onClubSheet: true), look: ClubScreensTests.looks[0], height: 874
            )
            defer { window.isHidden = true }
            let rest = try await Self.settledFrame(label, in: window)

            try await Copy.tap(try await Copy.element(label, in: window), in: window, until: Copy.locationCopied)
            #expect(UIPasteboard.general.string == Self.short)
            try await Task.sleep(for: .milliseconds(800))
            #expect(Self.isClosed(rest, in: window))
        }
    }

    @Test("a press held until it copies, then dragged away, leaves the next activation copying")
    func heldThenDraggedAway() async throws {
        try await withAccessibilityAutomation {
            let label = Self.label(Self.short, onClubSheet: true)
            let window = try ClubScreensTests.show(
                try Self.sheet(at: Self.short, onClubSheet: true), look: ClubScreensTests.looks[0], height: 874
            )
            defer { window.isHidden = true }
            UIPasteboard.general.string = "before"
            let rest = try await Self.settledFrame(label, in: window)
            let point = window.convert(Self.center(rest), from: window.screen.coordinateSpace)

            window.makeKeyAndVisible()
            let finger = try Finger(in: window)
            try finger.down(at: point)
            try await waitUntil { UIPasteboard.general.string == Self.short }
            let away = CGPoint(x: point.x, y: point.y + 200)
            try await finger.slide(from: point, to: away)
            try finger.up(at: away)
            try await Task.sleep(for: .milliseconds(600))

            UIPasteboard.general.string = "after"
            #expect(try await Copy.element(label, in: window).accessibilityActivate())
            try await waitUntil { UIPasteboard.general.string == Self.short }
        }
    }

    @Test("a tap soon after a held press slid off is a new tap and copies")
    func tapSoonAfterSlideOff() async throws {
        try await withAccessibilityAutomation {
            let label = Self.label(Self.short, onClubSheet: true)
            let window = try ClubScreensTests.show(
                try Self.sheet(at: Self.short, onClubSheet: true), look: ClubScreensTests.looks[0], height: 874
            )
            defer { window.isHidden = true }
            UIPasteboard.general.string = "before"
            let rest = try await Self.settledFrame(label, in: window)
            let point = window.convert(Self.center(rest), from: window.screen.coordinateSpace)

            window.makeKeyAndVisible()
            let finger = try Finger(in: window)
            try finger.down(at: point)
            try await waitUntil { UIPasteboard.general.string == Self.short }
            // The slide ends the press at its first steps; the tap lands 100 to 300 ms after.
            let off = CGPoint(x: window.bounds.maxX - 10, y: point.y)
            try await finger.slide(from: point, to: off, steps: 3)
            try finger.up(at: off)

            UIPasteboard.general.string = "after"
            try await Task.sleep(for: .milliseconds(90))
            try await fingerTap(at: point, in: window)
            try await waitUntil { UIPasteboard.general.string == Self.short }
        }
    }

    @Test("the sheet scrolls far enough to show the bottom of an open card drawn over the rows, its scroll indicator's track as long as before")
    func scrollReachesOpenCard() async throws {
        try await withAccessibilityAutomation {
            let location = Array(repeating: Self.long, count: 8).joined(separator: " ")
            let label = Self.label(location, onClubSheet: true)
            let window = try ClubScreensTests.show(
                try Self.sheet(at: location, onClubSheet: true), look: ClubScreensTests.looks[0], height: 600
            )
            defer { window.isHidden = true }
            let rest = try await Self.settledFrame(label, in: window)
            let origin = window.convert(rest, from: window.screen.coordinateSpace).origin
            let scroll = try #require(window.descendants(ofType: UIScrollView.self).first { $0.convert($0.bounds, to: window).contains(origin) })
            let indicatorInset = { scroll.safeAreaInsets.bottom + scroll.verticalScrollIndicatorInsets.bottom }
            let closedIndicatorInset = indicatorInset()

            #expect(try await Copy.element(label, in: window).accessibilityActivate())
            try await waitUntil { (accessibilityElement(labeled: label, in: window)?.accessibilityFrame.height ?? 0) > rest.height + 100 }
            let open = window.convert(try await Self.settledFrame(label, in: window), from: window.screen.coordinateSpace)
            #expect(indicatorInset() == closedIndicatorInset)
            let bottom = scroll.convert(open, from: window).maxY
            #expect(bottom <= scroll.contentSize.height + scroll.adjustedContentInset.bottom + 1, "card bottom \(bottom), content \(scroll.contentSize.height) + \(scroll.adjustedContentInset.bottom)")
        }
    }

    @Test("an open card on the course sheet is drawn over the Moodle section below the rows")
    func drawnOverMoodle() async throws {
        try await withAccessibilityAutomation {
            let location = Array(repeating: Self.long, count: 8).joined(separator: " ")
            let label = Self.label(location, onClubSheet: false)
            let sheet = Copy.CourseSheet(course: Copy.course(classroom: location), moodleHeight: 800)
            let window = try ClubScreensTests.show(AnyView(sheet), look: ClubScreensTests.looks[0], height: 1000)
            defer { window.isHidden = true }
            let rest = try await Self.settledFrame(label, in: window)

            #expect(try await Copy.element(label, in: window).accessibilityActivate())
            try await waitUntil { (accessibilityElement(labeled: label, in: window)?.accessibilityFrame.height ?? 0) > rest.height + 100 }
            let open = window.convert(try await Self.settledFrame(label, in: window), from: window.screen.coordinateSpace)
            let picture = window.picture()
            #expect((picture.brightness(at: CGPoint(x: open.minX + 30, y: open.maxY + 6)) ?? 1) < 0.1, "the card reaches the Moodle section")
            #expect((picture.brightness(at: CGPoint(x: open.minX + 30, y: open.maxY - 4)) ?? 0) > 0.99)
        }
    }

    @Test("a location with a line break opens its card to show every line")
    func lineBreakOpens() async throws {
        try await withAccessibilityAutomation {
            let location = "TR-313\n2F"
            let label = Self.label(location, onClubSheet: true)
            let window = try ClubScreensTests.show(
                try Self.sheet(at: location, onClubSheet: true), look: ClubScreensTests.looks[0], height: 874
            )
            defer { window.isHidden = true }
            let rest = try await Self.settledFrame(label, in: window)

            try await Copy.tap(try await Copy.element(label, in: window), in: window, until: Copy.locationCopied)
            try await waitUntil(timeout: Self.pictureWait) { Self.isOpen(rest, in: window) }
        }
    }

    @Test("at the largest text sizes, where the cards stack, an open card pushes the time card down")
    func stackedCardPushes() async throws {
        try await withAccessibilityAutomation {
            let label = Self.label(Self.long, onClubSheet: true)
            let window = try ClubScreensTests.show(
                try Self.sheet(at: Self.long, onClubSheet: true), look: ClubScreensTests.looks[2], height: 874
            )
            defer { window.isHidden = true }
            let club = try Copy.club(at: Self.long)
            let timeLabel = "\(String(localized: "class_table_club_time_label")), \(TimeRange.spoken(from: club.start, to: club.end))"
            _ = try await Self.settledFrame(label, in: window)
            let timeBefore = try await Self.frame(timeLabel, in: window)

            #expect(try await Copy.element(label, in: window).accessibilityActivate())
            try await waitUntil { (accessibilityElement(labeled: timeLabel, in: window)?.accessibilityFrame.minY ?? 0) > timeBefore.minY + 20 }
            try await Task.sleep(for: .milliseconds(600))
            window.saveSnapshot(as: "location-card-open-stacked")
        }
    }

    static let wholeWeek = [1: ["2", "3", "4"], 3: ["6", "7"], 5: ["2", "3", "4", "6", "7"]]

    @Test(
        "a tap or a held press on a time cut short opens its card across the row and copies nothing; a tap elsewhere closes it",
        arguments: [Duration.milliseconds(50), .seconds(1)]
    )
    func timeOpensAndCloses(holding: Duration) async throws {
        try await withAccessibilityAutomation {
            let label = "\(Copy.courseTime), M2, M3, M4, W6, W7, F2, F3, F4, F6, F7"
            let sheet = Copy.CourseSheet(course: Copy.course(schedule: Self.wholeWeek), weekday: nil)
            let window = try ClubScreensTests.show(AnyView(sheet), look: ClubScreensTests.looks[0], height: 874)
            defer { window.isHidden = true }
            UIPasteboard.general.string = "before"
            let rest = try await Self.settledFrame(label, in: window)
            let openOnly = [CGPoint(x: rest.minX - 6, y: rest.minY + 14), CGPoint(x: rest.minX - rest.width, y: rest.maxY + 6)]
                .map { window.convert($0, from: window.screen.coordinateSpace) }
            func brightness() -> [CGFloat] {
                let picture = window.picture()
                return openOnly.map { picture.brightness(at: $0) ?? 0.99 }
            }
            #expect(brightness().allSatisfy { $0 < 0.98 })

            window.makeKeyAndVisible()
            let center = window.convert(Self.center(rest), from: window.screen.coordinateSpace)
            try await fingerTap(at: center, in: window, holding: holding)
            try await waitUntil(timeout: Self.pictureWait) { brightness().allSatisfy { $0 > 0.99 } }
            try await Task.sleep(for: .milliseconds(600))
            window.saveSnapshot(as: "time-card-open")
            #expect(brightness().allSatisfy { $0 > 0.99 })
            #expect(UIPasteboard.general.string == "before")
            let location = Self.label("TR-313", onClubSheet: false)
            #expect(accessibilityElement(labeled: location, in: window) == nil, "the covered card still draws its shadow")

            let screen = window.convert(window.bounds, to: window.screen.coordinateSpace)
            try await Self.tap(CGPoint(x: screen.midX, y: screen.maxY - 40), in: window)
            try await waitUntil(timeout: Self.pictureWait) { brightness().allSatisfy { $0 < 0.98 } }
            _ = try await Copy.element(location, in: window)
        }
    }

    @Test("one card opens at a time, the last one opened on top, and a tap outside it closes it")
    func oneOpenCard() {
        let expansion = CardExpansion()
        expansion.cardMoved(.leading, to: CGRect(x: 0, y: 0, width: 100, height: 50), overhang: 0)
        expansion.cardMoved(.trailing, to: CGRect(x: 110, y: 0, width: 100, height: 50), overhang: 0)
        expansion.open(.leading)
        expansion.cardMoved(.leading, to: CGRect(x: 0, y: 0, width: 210, height: 80), overhang: 30)
        #expect(expansion.overhang == 30)
        expansion.tapped(at: CGPoint(x: 160, y: 20))
        #expect(expansion.open == .leading)

        expansion.open(.trailing)
        #expect(expansion.open == .trailing && expansion.front == .trailing)
        expansion.tapped(at: CGPoint(x: 160, y: 20))
        #expect(expansion.open == .trailing)
        expansion.tapped(at: CGPoint(x: 20, y: 20))
        #expect(expansion.open == nil && expansion.front == .trailing)
        expansion.cardMoved(.leading, to: CGRect(x: 0, y: 0, width: 100, height: 50), overhang: 0)
        #expect(expansion.overhang == 0)
    }

    @Test("holding a location cut short copies it and opens its card before the finger lifts")
    func holdOpens() async throws {
        try await withAccessibilityAutomation {
            let label = Self.label(Self.long, onClubSheet: true)
            let window = try ClubScreensTests.show(
                try Self.sheet(at: Self.long, onClubSheet: true), look: ClubScreensTests.looks[0], height: 874
            )
            defer { window.isHidden = true }
            UIPasteboard.general.string = "before"
            let rest = try await Self.settledFrame(label, in: window)
            let point = window.convert(Self.center(rest), from: window.screen.coordinateSpace)

            window.makeKeyAndVisible()
            let press = Task { try await fingerTap(at: point, in: window, holding: .seconds(2)) }
            let openedWhileHeld = try await PageMenuScreenTests.holds(within: .milliseconds(1500)) {
                UIPasteboard.general.string == Self.long && Self.isOpen(rest, in: window)
            }
            try await press.value
            #expect(openedWhileHeld)
            try await Task.sleep(for: .milliseconds(600))
            #expect(Self.isOpen(rest, in: window))
        }
    }
}
#endif
