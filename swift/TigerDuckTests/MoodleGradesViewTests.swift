import Foundation
import SwiftUI
import Testing
@testable import TigerDuck

@MainActor
struct MoodleGradeItemDisplayTests {
    private static func item(
        grade: String?, max: Double? = 100, module: String? = "assign", cmid: Int? = 9101, feedback: String = ""
    ) -> MoodleGradeItem {
        MoodleGradeItem(
            id: 1, name: "Lab 1", type: module == nil ? "manual" : "mod", module: module, cmid: cmid,
            grade: grade, maxGrade: max, isHidden: false, feedback: feedback
        )
    }

    @Test("the most is written beside a number, never beside a letter, a percentage or a scale's word")
    func maxBesideNumbersOnly() {
        #expect(Self.item(grade: "92.00").maxText == "100")
        #expect(Self.item(grade: "0").maxText == "100")
        #expect(Self.item(grade: "7,5", max: 10).maxText == "10")
        #expect(Self.item(grade: "9.5", max: 12.5).maxText == "12.5")
        #expect(Self.item(grade: "1200", max: 1500).maxText == "1500")
        #expect(Self.item(grade: "A-").maxText == nil)
        #expect(Self.item(grade: "92.00 %").maxText == nil)
        #expect(Self.item(grade: "Satisfactory", max: 3).maxText == nil)
        #expect(Self.item(grade: "92.00", max: nil).maxText == nil)
    }

    @Test("points show without the zeros ending them, as the assignment page shows a score; other grades stay whole")
    func shownGrade() {
        #expect(Self.item(grade: "85.00").shownGrade == "85")
        #expect(Self.item(grade: "92.50").shownGrade == "92.5")
        #expect(Self.item(grade: "7,25", max: 10).shownGrade == "7,25")
        #expect(Self.item(grade: "100").shownGrade == "100")
        #expect(Self.item(grade: "0.00").shownGrade == "0")
        #expect(Self.item(grade: "A-").shownGrade == "A-")
        #expect(Self.item(grade: "92.00 %").shownGrade == "92.00 %")
        #expect(Self.item(grade: nil).shownGrade == nil)
    }

    @Test("VoiceOver reads the grade with the most it could be")
    func spokenGrade() {
        let maximum = String(format: String(localized: "course_moodle_grade_out_of"), "100")
        #expect(maximum.contains("100"))
        #expect(Self.item(grade: "92.00").spokenGrade == "92, \(maximum)")
        #expect(Self.item(grade: "A-").spokenGrade == "A-")
        #expect(Self.item(grade: nil).spokenGrade == String(localized: "course_moodle_grade_pending"))
    }

    @Test("a hidden grade shows neither its grade nor its feedback")
    func hiddenShowsNothing() {
        let hidden = MoodleGradeItem(
            id: 1, name: "Lab 1", type: "mod", module: "assign", cmid: 9101, grade: "92.00", maxGrade: 100,
            isHidden: true, feedback: "Well done"
        )
        #expect(hidden.shownGrade == nil)
        #expect(hidden.maxText == nil)
        #expect(hidden.shownFeedback.isEmpty)
    }

    #if os(iOS)
    @Test("the assignment page shows the submission's grade, or the grade report's while no submission status is cached")
    func assignmentPageGrade() {
        let report = Self.item(grade: "85.00", feedback: "**Well done**")
        func submission(_ grade: MoodleAssignmentGrade?) -> MoodleAssignmentSubmission {
            MoodleAssignmentSubmission(
                status: "submitted", modified: nil, files: [], onlineText: nil, id: 1, takesComments: false, groupId: nil, grade: grade
            )
        }
        let graded = submission(MoodleAssignmentGrade(grade: "90.00 / 100.00", gradedAt: Date(timeIntervalSince1970: 0), feedback: "<p>Good</p>"))
        #expect(MoodleAssignmentDetails.shownGrade(of: nil, report: report)
            == .init(score: "85 / 100", gradedAt: nil, feedback: "**Well done**"))
        #expect(MoodleAssignmentDetails.shownGrade(of: graded, report: report)
            == .init(score: "90.00 / 100.00", gradedAt: Date(timeIntervalSince1970: 0), feedback: "Good"))
        #expect(MoodleAssignmentDetails.shownGrade(of: submission(nil), report: report) == nil)
        #expect(MoodleAssignmentDetails.shownGrade(of: nil, report: Self.item(grade: "85.00")) == .init(score: "85 / 100", gradedAt: nil, feedback: nil))
        #expect(MoodleAssignmentDetails.shownGrade(of: nil, report: Self.item(grade: nil)) == nil)
    }
    #endif

    @Test("the grades page lists items not graded yet, and an assignment takes its own grade, not an outcome's")
    func listedAndAssignmentGrade() {
        func item(_ id: Int, type: String = "mod", cmid: Int? = 9101, grade: String?, number: Int? = 0) -> MoodleGradeItem {
            MoodleGradeItem(
                id: id, name: "Item \(id)", type: type, module: type == "mod" ? "assign" : nil, cmid: cmid,
                grade: grade, maxGrade: 100, isHidden: false, feedback: "", itemNumber: number
            )
        }
        let grades = MoodleCourseGrades(items: [
            item(6, cmid: 9101, grade: "4", number: nil),
            item(1, cmid: 9101, grade: "3", number: 1000),
            item(2, cmid: 9101, grade: "92.00"),
            item(3, cmid: 9102, grade: nil),
            item(4, type: "category", cmid: nil, grade: "80.00", number: nil),
            item(5, type: "course", cmid: nil, grade: "88.00", number: nil),
        ])

        #expect(grades.listed.map(\.id) == [6, 1, 2, 3])
        #expect(grades.graded.map(\.id) == [6, 1, 2])
        #expect(grades.assignmentGrade(cmId: 9101)?.id == 2)
        #expect(grades.assignmentGrade(cmId: 9102) == nil)
    }

    @Test("VoiceOver announces whether feedback is open, and adds no state to an item without feedback")
    func feedbackExpandedState() {
        let maximum = String(format: String(localized: "course_moodle_grade_out_of"), "100")
        for (expanded, state) in [
            (false, String(localized: "course_moodle_grade_collapsed")),
            (true, String(localized: "course_moodle_grade_expanded")),
        ] {
            #expect(Self.item(grade: "92.00", feedback: "Well done").spokenGrade(isExpanded: expanded)
                == "92, \(maximum), \(state)")
            #expect(Self.item(grade: "A-", feedback: "Well done").spokenGrade(isExpanded: expanded) == "A-, \(state)")
            #expect(Self.item(grade: "A-").spokenGrade(isExpanded: expanded) == "A-")
        }
    }

    @Test("an assignment, a quiz and any other item each have their icon")
    func symbols() {
        #expect(Self.item(grade: "1", module: "assign").symbol == "doc.text")
        #expect(Self.item(grade: "1", module: "quiz").symbol == "checklist")
        #expect(Self.item(grade: "1", module: "workshop").symbol == "number")
        #expect(Self.item(grade: "1", module: nil, cmid: nil).symbol == "number")
    }

    @Test("a long press opens the item's activity, and an item no activity gives has none")
    func activityPage() {
        #expect(Self.item(grade: "1").activityPage == MoodlePage(path: "/mod/assign/view.php?id=9101"))
        #expect(Self.item(grade: "1", module: nil, cmid: nil).activityPage == nil)
        #expect(Self.item(grade: "1", cmid: nil).activityPage == nil)
        #expect(Self.item(grade: "1", module: "../login").activityPage == nil)
        #expect(MoodlePage.gradeReport(courseId: 20119).path == "/grade/report/user/index.php?id=20119")
    }
}

#if os(iOS)
import UIKit

@MainActor
@Suite(.serialized)
struct MoodleGradeRowTests {
    private static let longName = String(repeating: "期末專題書面報告與口頭簡報（含同儕互評）", count: 6)

    private static func item(name: String, grade: String = "100.00", feedback: String = "") -> MoodleGradeItem {
        MoodleGradeItem(
            id: 1, name: name, type: "mod", module: "assign", cmid: 9101, grade: grade,
            maxGrade: 100, isHidden: false, feedback: feedback
        )
    }

    private func size(_ item: MoodleGradeItem, width: CGFloat = 390, expanded: Bool = false) -> CGSize {
        let host = UIHostingController(
            rootView: MoodleGradeRow(item: item, accent: .blue, isExpanded: .constant(expanded))
        )
        return host.sizeThatFits(in: CGSize(width: width, height: CGFloat.greatestFiniteMagnitude))
    }

    @Test("the name stops at two lines, so a longer one does not grow the row")
    func nameStopsAtTwoLines() {
        let short = size(Self.item(name: "Lab 1")).height
        let long = size(Self.item(name: Self.longName)).height
        let longer = size(Self.item(name: Self.longName + Self.longName)).height

        #expect(long > short)
        #expect(abs(longer - long) < 0.5, "row grew from \(long)pt to \(longer)pt")
    }

    @Test("on a narrow screen a long scale word goes under the name, and the row keeps the screen's width")
    func longGradeGoesUnderTheName() {
        let width: CGFloat = 320
        let beside = size(Self.item(name: "Lab 1", grade: "Good"), width: width)
        let under = size(Self.item(name: "Lab 1", grade: "Exceeds expectations in every part of the brief"), width: width)

        #expect(beside.width <= width + 0.5)
        #expect(under.width <= width + 0.5, "row is \(under.width)pt wide")
        #expect(under.height > beside.height + 10)
    }

    @Test("feedback shows under the row only while it is open")
    func feedbackOpensInPlace() {
        let item = Self.item(name: "Lab 1", feedback: "Clear structure, **good** tests.")

        #expect(size(item, expanded: true).height > size(item).height + 10)
    }

    @MainActor
    @Observable
    final class Feedback { var isOpen = false }

    /// Around the row, to follow it by: SwiftUI draws the row itself in views of its own.
    private struct Marker: UIViewRepresentable {
        final class View: UIView {}
        func makeUIView(context: Context) -> View { View() }
        func updateUIView(_ view: View, context: Context) {}
    }

    private struct Page: View {
        @Bindable var feedback: Feedback

        var body: some View {
            List {
                VStack(spacing: 0) {
                    Marker().frame(height: 40)
                    MoodleGradeRow(
                        item: MoodleGradeRowTests.item(
                            name: MoodleGradeRowTests.longName, feedback: String(repeating: "Clear structure, **good** tests. ", count: 4)
                        ),
                        accent: .blue, isExpanded: $feedback.isOpen
                    )
                    .background(Marker())
                    Marker().frame(height: 40)
                }
                .growsFromItsTop()
            }
            .listStyle(.plain)
        }
    }

    private static func drawnFrame(of view: UIView) -> CGRect {
        sequence(first: view, next: \.superview).dropFirst().reduce(view.layer.presentation()?.frame ?? view.frame) { frame, holder in
            let layer = holder.layer.presentation() ?? holder.layer
            return frame.offsetBy(dx: layer.frame.minX - layer.bounds.minX, dy: layer.frame.minY - layer.bounds.minY)
        }
    }

    @Test("opening and closing the feedback moves only what is under it, and squeezes nothing")
    func feedbackOpensDownward() async throws {
        let feedback = Feedback()
        let window = try ClubScreensTests.show(Page(feedback: feedback), look: ClubScreensTests.looks[0])
        defer { window.isHidden = true }
        try await waitUntil { window.descendants(ofType: Marker.View.self).count == 3 }
        try await Task.sleep(for: .milliseconds(500))
        let markers = window.descendants(ofType: Marker.View.self).sorted { Self.drawnFrame(of: $0).minY < Self.drawnFrame(of: $1).minY }
        let (closed, top) = (Self.drawnFrame(of: markers[1]).height, Self.drawnFrame(of: markers[0]).minY)

        for isOpen in [true, false] {
            withAnimation(.easeInOut(duration: 0.25)) { feedback.isOpen = isOpen }
            var frames: [[CGRect]] = []
            for _ in 0..<35 {
                frames.append(markers.map(Self.drawnFrame))
                try await Task.sleep(for: .milliseconds(16))
            }
            window.saveSnapshot(as: "grade-feedback-\(isOpen ? "open" : "closed")")
            let trace = "\(frames.map { $0.map { "\($0.minY.rounded()) \($0.height.rounded())" } })"
            #expect(frames.allSatisfy { abs($0[0].minY - top) < 0.5 && abs($0[1].minY - top - 40) < 0.5 }, "\(trace)")
            #expect(frames.allSatisfy { $0[1].height > closed - 0.5 }, "\(trace)")
            let heights = frames.map { $0[1].height }
            #expect(zip(heights, heights.dropFirst()).allSatisfy { isOpen ? $1 >= $0 - 0.5 : $1 <= $0 + 0.5 }, "\(trace)")
            #expect(isOpen ? heights.last! > closed + 40 : abs(heights.last! - closed) < 0.5, "\(trace)")
        }
    }

    @Test("an item not graded yet keeps its feedback closed")
    func pendingKeepsFeedbackClosed() {
        let item = MoodleGradeItem(
            id: 1, name: "Lab 1", type: "mod", module: "assign", cmid: 9101, grade: nil, maxGrade: 100,
            isHidden: false, feedback: "Clear structure."
        )

        #expect(abs(size(item, expanded: true).height - size(item).height) < 0.5)
    }
}
#endif
