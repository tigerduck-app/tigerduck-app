import SwiftUI
import Testing
#if os(iOS)
import UIKit
#endif
@testable import TigerDuck

struct TouchAreaTests {
    @Test("a small control is touched 44 points wide and tall around its middle, a larger one over all of it", arguments: [
        (TouchArea(), CGRect(x: 0, y: 0, width: 14, height: 14), CGRect(x: -15, y: -15, width: 44, height: 44)),
        (TouchArea(), CGRect(x: 10, y: 0, width: 60, height: 18), CGRect(x: 10, y: -13, width: 60, height: 44)),
        (TouchArea(width: 30, height: 30), CGRect(x: 0, y: 0, width: 20, height: 24), CGRect(x: -5, y: -3, width: 30, height: 30)),
        (TouchArea(), CGRect(x: 0, y: 0, width: 80, height: 50), CGRect(x: 0, y: 0, width: 80, height: 50)),
    ])
    func area(shape: TouchArea, control: CGRect, touched: CGRect) {
        #expect(shape.path(in: control).boundingRect == touched)
    }
}

#if os(iOS)
@MainActor
@Suite(.serialized)
struct TouchAreaScreenTests {
    private final class Taps { var names: [String] = [] }

    @Test("a finger beside a banner's X closes it, and one anywhere on Sign In Again signs in")
    func bannerClose() async throws {
        let taps = Taps()
        try await withAccessibilityAutomation {
            let window = try ClubScreensTests.show(NTUSTReauthErrorBanner(
                message: "The school did not answer.", onRetry: { taps.names.append("again") }, onDismiss: { taps.names.append("close") }
            ), look: ClubScreensTests.looks[0], height: 300)
            defer { window.isHidden = true }

            try await Self.tap(String(localized: "action_close"), offBy: CGPoint(x: 14, y: -14), in: window) { taps.names.contains("close") }
            let again = String(localized: "action_sign_in_again")
            let width = try await CopyToastScreenTests.element(again, in: window).accessibilityFrame.width
            for offset in [0, width / 2 - 1] {
                taps.names = []
                try await Self.tap(again, offBy: CGPoint(x: offset, y: 0), in: window) { !taps.names.isEmpty }
                #expect(taps.names.allSatisfy { $0 == "again" }, "\(offset) of \(width)")
            }
        }
    }

    @Test("on a narrow screen in the largest text a banner's button goes below its message, and each button takes its own finger")
    func bannerStacks() async throws {
        let taps = Taps()
        let message = "The school did not answer."
        try await withAccessibilityAutomation {
            let window = try ClubScreensTests.show(NTUSTReauthErrorBanner(
                message: message, onRetry: { taps.names.append("again") }, onDismiss: { taps.names.append("close") }
            ), look: ClubScreensTests.Look(style: .light, textSize: .accessibilityExtraExtraExtraLarge), width: 320, height: 800)
            defer { window.isHidden = true }
            let again = String(localized: "action_sign_in_again"), close = String(localized: "action_close")
            let text = try await CopyToastScreenTests.element(message, in: window).accessibilityFrame
            let button = try await CopyToastScreenTests.element(again, in: window).accessibilityFrame
            let cross = try await CopyToastScreenTests.element(close, in: window).accessibilityFrame

            #expect(button.minY >= text.maxY, "\(button) is not below \(text)")
            #expect(button.maxX <= cross.minX, "\(button) runs into \(cross)")
            #expect(text.minX >= 0 && cross.maxX <= 320)
            for (label, name) in [(again, "again"), (close, "close")] {
                taps.names = []
                try await Self.tap(label, offBy: .zero, in: window) { !taps.names.isEmpty }
                #expect(taps.names.allSatisfy { $0 == name })
            }
        }
    }

    @Test("a finger above or below a chip still picks it in the bar that scrolls", arguments: [-20, 20] as [CGFloat])
    func chip(below: CGFloat) async throws {
        let taps = Taps()
        try await withAccessibilityAutomation {
            let window = try ClubScreensTests.show(FilterChipBar(
                options: [("a", "Academic"), ("b", "Student affairs")], selected: [], policy: VisualStylePolicy(preset: .default)
            ) { taps.names.append($0) }, look: ClubScreensTests.looks[0], height: 300)
            defer { window.isHidden = true }

            try await Self.tap("Student affairs", offBy: CGPoint(x: 0, y: below), in: window) { !taps.names.isEmpty }
            #expect(taps.names.allSatisfy { $0 == "b" })
        }
    }

    @Test("a finger above or below a building's chip picks the building", arguments: [-20, 20] as [CGFloat])
    func buildingChip(below: CGFloat) async throws {
        let taps = Taps()
        let rooms = ["TR-209", "EE-201"].map { RoomUsage(room: $0, slots: Array(repeating: .free, count: 14)) }
        try await withAccessibilityAutomation {
            let window = try ClubScreensTests.show(BuildingSection(
                directory: BuildingDirectory(rooms: rooms, period: 2), shown: "TR", period: 2, ended: 0,
                policy: VisualStylePolicy(preset: .default), name: { "Building \($0)" },
                onPick: { taps.names.append($0) }, onMove: { _, _ in }, onNextPeriod: nil,
                onRoom: { _ in taps.names.append("room") }
            ) { EmptyView() }, look: ClubScreensTests.looks[0], height: 400)
            defer { window.isHidden = true }

            try await Self.tap("Building EE", offBy: CGPoint(x: 0, y: below), in: window) { !taps.names.isEmpty }
            #expect(taps.names.allSatisfy { $0 == "EE" })
        }
    }

    /// Another suite's window can cover this one, and on iOS 26.5 a new window's first touch can go
    /// nowhere, so a tap that did nothing is made again.
    static func tap(
        _ label: String, offBy offset: CGPoint, in window: UIWindow, until done: @escaping @MainActor () -> Bool
    ) async throws {
        let element = try await CopyToastScreenTests.element(label, in: window)
        let frame = window.convert(element.accessibilityFrame, from: window.screen.coordinateSpace)
        for _ in 0..<5 where !done() {
            window.makeKeyAndVisible()
            try await fingerTap(at: CGPoint(x: frame.midX + offset.x, y: frame.midY + offset.y), in: window)
            _ = try await PageMenuScreenTests.holds(within: .seconds(2), done)
        }
        #expect(done(), "no tap \(offset) from the middle of \(label) arrived; it is drawn in \(frame)")
    }
}
#endif
