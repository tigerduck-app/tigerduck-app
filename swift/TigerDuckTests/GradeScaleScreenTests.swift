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

    @Test("every band of the scale is read whole and fits a 375 pt phone's popover", arguments: looks)
    func scaleFits(look: Look) async throws {
        try await withAccessibilityAutomation {
            let window = try ClubScreensTests.show(
                GradeScaleTable().frame(width: 343).background(Color.backgroundPrimary), look: look, width: 375, height: 812
            )
            defer { window.isHidden = true }
            @MainActor func row(_ band: NTUSTGradePoints.Band) -> NSObject? {
                exposedAccessibilityElements(in: window).first { $0.accessibilityLabel?.hasPrefix("\(band.letter), ") == true }
            }
            try await waitUntil { NTUSTGradePoints.bands.first.map { row($0) != nil } == true }
            window.saveSnapshot(as: "grade-scale-\(look.testDescription)")

            var top: CGFloat = 0
            for band in NTUSTGradePoints.bands.prefix(8) {
                let shown = try #require(row(band), "\(band.letter)")
                let frame = Self.frame(shown, in: window)
                #expect(frame.minX >= 16 + 20 - 0.5 && frame.maxX <= 375 - 36 + 0.5 && frame.width > 120, "\(band.letter) \(frame)")
                #expect(frame.minY >= top - 0.5 && frame.height > 12, "\(band.letter) \(frame)")
                top = frame.maxY
                #expect(shown.accessibilityLabel?.contains("\(band.scores.lowerBound)") == true, "\(shown.accessibilityLabel ?? "")")
            }
        }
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
