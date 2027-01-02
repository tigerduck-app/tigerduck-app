#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct FontSizePageTests {
    private final class Asked { var percents: [Int] = [] }

    @Test("the page shows the whole class table at the page's width under the three size buttons", arguments: ClubScreensTests.looks)
    func buttons(look: ClubScreensTests.Look) async throws {
        try await withAccessibilityAutomation {
            let model = ClassTableViewModel()
            model.grid.onCoursesChange = {}
            model.courses = [
                SDCourse(courseNo: "CS1001", courseName: "微積分（一）", schedule: [1: ["3", "4"], 3: ["8"]]),
                SDCourse(courseNo: "CS1002", courseName: "電腦網路導論與實習", schedule: [2: ["6", "7"]]),
                SDCourse(courseNo: "CS1003", courseName: "普通物理實驗", schedule: [4: ["6", "7", "8"]]),
            ]
            let asked = Asked()
            let page = NavigationStack {
                FontSizePage(viewModel: model, preferences: AppPreferences()) { asked.percents.append($0) }
            }
            let window = try ClubScreensTests.show(page, look: look, height: 812)
            defer { window.isHidden = true }
            let labels = [
                String(localized: "text_size_smaller"), String(localized: "text_size_larger"),
                "\(String(localized: "settings_font_size_reset_button")), \(PageZoom.text(AppPreferences().courseNamePercent))",
            ]
            try await waitUntil { labels.allSatisfy { accessibilityElement(labeled: $0, in: window) != nil } }
            try await Task.sleep(for: .milliseconds(300))
            window.saveSnapshot(as: "font-size-page-\(look.testDescription)")
            for label in labels {
                let frame = try #require(accessibilityElement(labeled: label, in: window)).accessibilityFrame
                try await fingerTap(at: CGPoint(x: frame.midX, y: frame.midY), in: window)
            }
            try await waitUntil { asked.percents.count == labels.count }
            let now = AppPreferences().courseNamePercent
            #expect(asked.percents == [PageZoom.courseName.smaller(than: now), PageZoom.courseName.larger(than: now), 100])
        }
    }
}
#endif
