import Foundation
import Observation
import os
import Testing
@testable import TigerDuck

@MainActor
struct FinalGradeTests {
    @Test("a course's final grade is the one the school gave it that term, and none while it is pending", arguments: [
        ("A+", GradeStatus.graded, "A+"), ("", .withdrew, String(localized: "score_grade_withdrew")),
        ("通過", .passed, String(localized: "score_grade_passed")),
        ("不通過", .passed, String(localized: "score_grade_failed")), ("", .pending, nil), ("?", .unknown, nil),
    ] as [(String, GradeStatus, String?)])
    func finalGrade(grade: String, status: GradeStatus, shown: String?) {
        let course = CourseGrade(
            index: 0, term: "1151", code: "CS2001301", name: "Algorithms", credits: 3, creditType: .normal, grade: grade,
            status: status, remark: "", geDimension: nil, distanceLearning: false, manualGrade: .aPlus
        )
        var report = ScoreReport.empty
        report.courses = [course]
        let reports = ScoreReports(stored: { [report] _ in (report, Date()) })

        #expect(reports.finalGrade(of: "CS2001301", in: "1151", studentId: "B00000000") == shown)
        #expect(reports.finalGrade(of: "CS2001301", in: "1142", studentId: "B00000000") == nil)
    }

    @Test("a report kept while a course's details are open makes them read the grade again")
    func keptReportIsFollowed() {
        let studentId = "TEST\(UUID().uuidString)"
        defer { ScoreReportFiles.shared.invalidateScoreReport(studentId: studentId) }
        let told = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking { _ = ScoreReports.revision } onChange: { told.withLock { $0 = true } }
        ScoreReportFiles.shared.saveScoreReport(.empty, studentId: studentId)
        #expect(told.withLock { $0 })
    }
}
