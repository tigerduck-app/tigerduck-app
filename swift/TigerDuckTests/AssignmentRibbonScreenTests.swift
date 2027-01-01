#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct AssignmentRibbonScreenTests {
    private static let hour: TimeInterval = 3600

    private static func assignments(now: Date) -> [SDAssignment] {
        func make(
            _ id: Int, _ title: String, due hours: Double?, submitted: Double? = nil, ignored: Bool = false, published: Double? = nil
        ) -> SDAssignment {
            SDAssignment(
                assignmentId: "\(id)", courseNo: "CS1", courseName: "Supply Chain Management", title: title,
                dueDate: hours.map { now + $0 * hour }, isCompleted: submitted != nil, isArchived: ignored,
                moodleUrl: "https://moodle2.ntust.edu.tw/mod/assign/view.php?id=\(id)",
                submittedAt: submitted.map { now + $0 * hour }, publishedAt: published.map { now + $0 * hour }
            )
        }
        return [
            make(1, "Open", due: 96), make(2, "Submitted", due: 14, submitted: -2), make(3, "Graded", due: -24, submitted: -30),
            make(4, "Ignored", due: -48, ignored: true), make(5, "Late", due: -72, submitted: -60), make(6, "Overdue", due: -96),
            make(7, "Undated", due: nil, published: -80),
        ]
    }

    private static let grades = AssignmentGrades(
        reports: [1: (grades: MoodleCourseGrades(items: [
            MoodleGradeItem(
                id: 1, name: "", type: "mod", module: "assign", cmid: 3, grade: "92.00", maxGrade: 100, isHidden: false, feedback: "",
                itemNumber: 0
            ),
        ]), fetchedAt: .distantPast)],
        news: []
    )

    private static func row(_ title: String, in window: UIWindow) -> NSObject? {
        exposedAccessibilityElements(in: window).first { $0.accessibilityLabel?.hasPrefix("\(title), ") == true }
    }

    struct Shot: CustomTestStringConvertible {
        let look: ClubScreensTests.Look
        let preset: VisualPreset
        let showsScores: Bool

        var testDescription: String { "\(look.testDescription)-\(preset)-\(showsScores ? "scores" : "plain")" }
    }

    private static let shots = [
        Shot(look: ClubScreensTests.looks[0], preset: .default, showsScores: false),
        Shot(look: ClubScreensTests.Look(style: .dark, textSize: .large), preset: .default, showsScores: true),
        Shot(look: ClubScreensTests.Look(style: .light, textSize: .accessibilityExtraLarge), preset: .default, showsScores: true),
    ]

    @Test("every card but the one still to do has a ribbon in its corner, and VoiceOver says the same", arguments: shots)
    func ribbons(shot: Shot) async throws {
        try await withAccessibilityAutomation {
            let list = ScrollView {
                UpcomingAssignmentsView(
                    assignments: Self.assignments(now: AppClock.now()), policy: VisualStylePolicy(preset: shot.preset), filter: .all,
                    grades: Self.grades, showsScores: shot.showsScores
                )
                .padding(.vertical)
            }
            .background(Color.backgroundPrimary)
            let window = try ClubScreensTests.show(list, look: shot.look, height: shot.look.textSize == .large ? 812 : 2000)
            defer { window.isHidden = true }
            try await waitUntil { Self.row("Undated", in: window) != nil }
            try await Task.sleep(for: .milliseconds(400))
            window.saveSnapshot(as: "assignment-ribbons-\(shot.testDescription)")

            let titles = ["Open", "Submitted", "Graded", "Ignored", "Late", "Overdue", "Undated"]
            let rows = try titles.map { try #require(Self.row($0, in: window), "\($0)") }
            let picture = window.picture()
            let padding = TigerDuckTheme.Spacing.lg
            func corner(_ row: NSObject) -> CGFloat? {
                let frame = window.convert(row.accessibilityFrame, from: window.screen.coordinateSpace)
                return picture.brightness(at: CGPoint(x: window.bounds.maxX - padding - 16, y: frame.minY - padding + 3))
            }
            let plain = try #require(corner(rows[0]))
            let marked = try rows.map { try abs(#require(corner($0)) - plain) > 0.02 }
            #expect(marked == [false, true, true, true, true, true, false], "\(rows.map { corner($0) ?? -1 })")

            let graded = rows[2].accessibilityLabel ?? ""
            #expect(graded.contains(String(localized: "assignment_status_graded")), "\(graded)")
            #expect(graded.contains("92") == shot.showsScores, "\(graded)")
            #expect(rows[6].accessibilityLabel?.contains("\u{2014}") == false)

            let order = rows.map(\.accessibilityFrame.minY)
            #expect(order[6] > order[4] && order[6] < order[5], "\(order)")
        }
    }
}
#endif
