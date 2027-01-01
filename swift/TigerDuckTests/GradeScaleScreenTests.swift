#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct GradeScaleScreenTests {
    typealias Look = ClubScreensTests.Look

    private static let looks = [
        Look(style: .light, textSize: .large), Look(style: .dark, textSize: .extraExtraExtraLarge),
        Look(style: .light, textSize: .accessibilityExtraExtraExtraLarge),
    ]

    private static func frame(_ element: NSObject, in window: UIWindow) -> CGRect {
        window.convert(element.accessibilityFrame, from: window.screen.coordinateSpace)
    }

    @Test("the button's popover reads every band of the scale whole on a 375 pt phone", arguments: looks)
    func scaleFits(look: Look) async throws {
        try await withAccessibilityAutomation {
            let window = try ClubScreensTests.show(
                VStack { HStack { Spacer(); GradeScaleButton() }; Spacer() }, look: look, width: 375, height: 812
            )
            let host = try #require(window.rootViewController)
            defer {
                host.dismiss(animated: false)
                window.isHidden = true
            }
            let button = String(localized: "score_grade_scale")
            try await waitUntil { accessibilityElement(labeled: button, in: host.view) != nil }
            _ = try #require(accessibilityElement(labeled: button, in: host.view)).accessibilityActivate()
            try await waitUntil { host.presentedViewController?.transitionCoordinator == nil && host.presentedViewController != nil }
            let popover = try #require(host.presentedViewController?.view)
            @MainActor func row(_ band: NTUSTGradePoints.Band) -> NSObject? {
                exposedAccessibilityElements(in: popover).first { $0.accessibilityLabel?.hasPrefix("\(band.letter), ") == true }
            }
            try await waitUntil { NTUSTGradePoints.bands.allSatisfy { row($0) != nil } }
            window.saveSnapshot(as: "grade-scale-\(look.testDescription)")

            let scroll = try #require(Self.scrollView(in: popover))
            var top: CGFloat = 0
            for band in NTUSTGradePoints.bands {
                let shown = try #require(row(band), "\(band.letter)")
                let inContent = scroll.convert(Self.frame(shown, in: window), from: window)
                #expect(inContent.minY >= top - 0.5 && inContent.height > 12, "\(band.letter) \(inContent)")
                top = inContent.maxY

                scroll.scrollRectToVisible(inContent, animated: false)
                let visible = scroll.convert(scroll.bounds, to: window)
                let frame = window.convert(inContent, from: scroll)
                #expect(visible.insetBy(dx: -0.5, dy: -0.5).contains(frame) && frame.width > 120, "\(band.letter) \(frame) in \(visible)")
                #expect(window.bounds.contains(frame), "\(band.letter) \(frame)")
                #expect(shown.accessibilityLabel?.contains("\(band.scores.lowerBound)") == true, "\(shown.accessibilityLabel ?? "")")
            }
            #expect(scroll.contentSize.width <= scroll.bounds.width + 0.5)
        }
    }

    private static func showButton(_ placement: GradeScaleButton.Placement) throws -> UIWindow {
        try ClubScreensTests.show(
            NavigationStack {
                Color.clear.toolbar {
                    switch placement {
                    case .header: HeaderToolbarItem { GradeScaleButton() }
                    case .toolbar: ToolbarItem(placement: .topBarTrailing) { GradeScaleButton(placement: .toolbar) }
                    }
                }
            },
            look: looks[0], width: 375, height: 812
        )
    }

    @Test("a tap on the button while the scale still closes opens it again", arguments: [GradeScaleButton.Placement.header, .toolbar], [false, true])
    func aTapWhileClosingOpensAgain(placement: GradeScaleButton.Placement, closedWhileOpening: Bool) async throws {
        try await withAccessibilityAutomation {
            let window = try Self.showButton(placement)
            let host = try #require(window.rootViewController)
            defer {
                host.dismiss(animated: false)
                window.isHidden = true
            }
            let button = String(localized: "score_grade_scale")
            try await waitUntil { accessibilityElement(labeled: button, in: host.view) != nil }
            let circle = Self.frame(try #require(accessibilityElement(labeled: button, in: host.view)), in: window)
            let center = CGPoint(x: circle.midX, y: circle.midY)
            try await fingerTap(at: center, in: window)
            try await waitUntil {
                host.presentedViewController.map { closedWhileOpening || !$0.isBeingPresented } == true
            }
            let first = try #require(host.presentedViewController)
            try await fingerTap(at: CGPoint(x: 40, y: 600), in: window)
            try await waitUntil { first.isBeingDismissed }
            // UIKit drops a touch in the first frames of a dismissal.
            try await Task.sleep(for: .milliseconds(150))
            try await fingerTap(at: center, in: window)
            try await waitUntil { host.presentedViewController.map { $0 !== first && !$0.isBeingPresented } == true }
        }
    }

    @Test("a second tap before the scale appears does not bring it back once it closes")
    func aSecondTapIsNotKept() {
        var scale = CompactPopoverState()
        scale.open()
        scale.open()
        scale.appeared()
        #expect(scale.isShown && !scale.opensAgain)
    }

    @Test("a tap outside closes the scale while it still opens, and a tap on it does not", arguments: [GradeScaleButton.Placement.header, .toolbar])
    func aTapWhileOpeningCloses(placement: GradeScaleButton.Placement) async throws {
        try await withAccessibilityAutomation {
            let window = try Self.showButton(placement)
            let host = try #require(window.rootViewController)
            defer {
                host.dismiss(animated: false)
                window.isHidden = true
            }
            let button = String(localized: "score_grade_scale")
            try await waitUntil { accessibilityElement(labeled: button, in: host.view) != nil }
            let circle = Self.frame(try #require(accessibilityElement(labeled: button, in: host.view)), in: window)
            try await fingerTap(at: CGPoint(x: circle.midX, y: circle.midY), in: window)
            try await waitUntil { host.presentedViewController != nil }
            let scale = try #require(host.presentedViewController)
            try await fingerTap(at: CGPoint(x: circle.midX - 60, y: circle.maxY + 120), in: window)
            try await waitUntil { !scale.isBeingPresented }
            #expect(!scale.isBeingDismissed && host.presentedViewController === scale)

            let outside = CGPoint(x: 40, y: 600)
            try await fingerTap(at: outside, in: window)
            try await waitUntil { host.presentedViewController == nil }
            var tappedWhileOpening = 0
            for _ in 0..<6 where tappedWhileOpening < 2 {
                try await fingerTap(at: CGPoint(x: circle.midX, y: circle.midY), in: window)
                try await waitUntil { host.presentedViewController != nil }
                if host.presentedViewController?.isBeingPresented == true { tappedWhileOpening += 1 }
                try await fingerTap(at: outside, in: window)
                try await waitUntil { host.presentedViewController == nil }
            }
            #expect(tappedWhileOpening == 2)
        }
    }

    private static func scrollView(in view: UIView) -> UIScrollView? {
        (view as? UIScrollView) ?? view.subviews.lazy.compactMap(scrollView).first
    }

    private struct Pushed: View {
        let title: String

        var body: some View {
            NavigationStack(path: .constant([1])) {
                Color.clear.navigationDestination(for: Int.self) { _ in
                    Color.clear.moodleListChrome(
                        title: title, page: .course(1), showsSettings: false, showsGradeScale: true,
                        load: MoodleLoad(status: .failed), refresh: {}
                    )
                }
            }
        }
    }

    @Test(
        "the failed load's dot, the scale and the open button stand beside each other on a 375 pt phone",
        arguments: ["course_detail_assignments_label", "course_detail_moodle_grades_label"]
    )
    func dotKeepsItsPlace(titleKey: String) async throws {
        try await withAccessibilityAutomation {
            let title = String(localized: String.LocalizationValue(titleKey))
            let window = try ClubScreensTests.show(Pushed(title: title), look: Self.looks[0], width: 375, height: 812)
            defer { window.isHidden = true }
            let labels = [
                SyncStatusDot.statusText(.failed), String(localized: "score_grade_scale"), String(localized: "action_open_in_moodle"),
            ]
            @MainActor func element(_ label: String) -> NSObject? { PageMenuScreenTests.readElement(labeled: label, in: window) }
            try await waitUntil { labels.allSatisfy { element($0) != nil } }
            try await Task.sleep(for: .milliseconds(400))
            window.saveSnapshot(as: "moodle-bar-\(titleKey)")

            let frames = try labels.map { Self.frame(try #require(element($0)), in: window) }
            #expect(frames.allSatisfy { $0.width > 0 && $0.maxX <= 375 }, "\(frames)")
            for (left, right) in zip(frames, frames.dropFirst()) { #expect(left.maxX <= right.minX + 0.5, "\(frames)") }
            #expect(ClubScreensTests.shows(title, in: window))
        }
    }
}
#endif
