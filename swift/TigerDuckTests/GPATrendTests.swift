import Foundation
import Testing
@testable import TigerDuck

private func course(
    _ term: String, _ code: String, credits: Double?, grade: String, status: GradeStatus = .graded, type: CreditType = .normal
) -> CourseGrade {
    CourseGrade(
        index: nil, term: term, code: code, name: code, credits: credits, creditType: type,
        grade: grade, status: status, remark: "", geDimension: nil, distanceLearning: false
    )
}

private func pending(_ term: String, _ code: String, credits: Double) -> CourseGrade {
    course(term, code, credits: credits, grade: "成績未到", status: .pending)
}

struct NTUSTGradePointsTests {
    @Test("every score from 0 to 100 has one band, and a higher band never has fewer points")
    func bandsCoverEveryScore() {
        #expect(NTUSTGradePoints.bands.reversed().flatMap(\.scores) == Array(0...100))
        #expect(NTUSTGradePoints.bands.map(\.points) == NTUSTGradePoints.bands.map(\.points).sorted(by: >))
    }

    @Test func lettersFollowTheOfficialTable() {
        #expect(NTUSTGradePoints.points(forGrade: "A+") == 4.3)
        #expect(NTUSTGradePoints.points(forGrade: " b- ") == 2.7)
        #expect(NTUSTGradePoints.points(forGrade: "Ｃ＋") == 2.3)
        #expect(NTUSTGradePoints.points(forGrade: "X") == 0)
    }

    @Test func numbersFallBackToThePercentBands() {
        #expect(NTUSTGradePoints.points(forGrade: "90") == 4.3)
        #expect(NTUSTGradePoints.points(forGrade: "84") == 3.7)
        #expect(NTUSTGradePoints.points(forGrade: "59") == 1.0)
        #expect(NTUSTGradePoints.points(forGrade: "12") == 0)
    }

    @Test func nonGradesCarryNoPoints() {
        #expect(NTUSTGradePoints.points(forGrade: "通過") == nil)
        #expect(NTUSTGradePoints.points(forGrade: "成績未到") == nil)
        #expect(NTUSTGradePoints.points(forGrade: "") == nil)
    }

    @Test func gpaIsCreditWeightedOverGradedCoursesOnly() {
        let courses = [
            course("1142", "A", credits: 3, grade: "A+"),
            course("1142", "B", credits: 1, grade: "C"),
            course("1142", "C", credits: 2, grade: "成績未到", status: .pending),
            course("1142", "D", credits: 1, grade: "通過", status: .passed),
            course("1142", "E", credits: 0, grade: "A"),
            course("1142", "F", credits: nil, grade: "A"),
        ]
        let gpa = NTUSTGradePoints.gpa(of: courses)
        #expect(gpa != nil && abs(gpa! - (4.3 * 3 + 2.0) / 4) < 1e-9)
        #expect(NTUSTGradePoints.gpa(of: [course("1142", "C", credits: 2, grade: "成績未到", status: .pending)]) == nil)
    }
}

@MainActor
struct GPATrendPointTests {
    @Test func publishedRankingWinsAndUnrankedTermGetsProvisionalPoint() {
        let report = ScoreReport(
            student: "B11315000", currentTerm: "1142",
            rankings: [SemesterRanking(
                term: "1141",
                semester: RankingStats(classRank: 3, deptRank: 10, gpa: 3.9),
                cumulative: RankingStats(classRank: 4, deptRank: 12, gpa: 3.85)
            )],
            courses: [
                course("1141", "A", credits: 3, grade: "A"),
                course("1142", "B", credits: 2, grade: "A+"),
                course("1142", "C", credits: 2, grade: "B"),
                course("1142", "D", credits: 3, grade: "成績未到", status: .pending),
                course("1151", "E", credits: 3, grade: "成績未到", status: .pending),
            ],
            creditSummary: .empty
        )
        let trend = GPATrendPoint.trend(for: report)
        #expect(trend.map(\.term) == ["1141", "1142"])
        #expect(!trend[0].semesterIsEstimate && !trend[0].cumulativeIsEstimate)
        #expect(trend[0].semester.gpa == 3.9)
        #expect(trend[1].semesterIsEstimate && trend[1].cumulativeIsEstimate)
        #expect(trend[1].semester.classRank == nil)
        #expect(abs(trend[1].semester.gpa! - 3.65) < 1e-9)
        #expect(abs(trend[1].cumulative.gpa! - (4.0 * 3 + 4.3 * 2 + 3.0 * 2) / 7) < 1e-9)
    }

    @Test("a padded year before 100 comes first, and its cumulative GPA counts no later term")
    func paddedYearBefore100IsTheEarliest() {
        let report = ScoreReport(
            student: "B9915000", currentTerm: "1001", rankings: [],
            courses: [course("1001", "B", credits: 3, grade: "C"), course("99 1", "A", credits: 3, grade: "A")],
            creditSummary: .empty
        )
        let trend = GPATrendPoint.trend(for: report)
        #expect(trend.map(\.term) == ["99 1", "1001"])
        #expect(trend.first?.cumulative.gpa == 4.0)
        #expect(trend.last?.cumulative.gpa == 3.0)
        #expect(trend.allSatisfy { !$0.semesterIsEstimate && !$0.cumulativeIsEstimate })
    }

    private static let ranked = SemesterRanking(
        term: "1141",
        semester: RankingStats(classRank: 3, deptRank: 10, gpa: 3.9), cumulative: RankingStats(classRank: 4, deptRank: 12, gpa: 3.85)
    )

    @Test("a grade the student picked counts as an estimate, even in a term the school ranked, and only until the school's own comes")
    func manualGrades() {
        var report = ScoreReport(
            student: "B11315000", currentTerm: "1142", rankings: [Self.ranked],
            courses: [
                course("1141", "A", credits: 3, grade: "A"), pending("1141", "P", credits: 1), pending("1142", "Q", credits: 2),
            ],
            creditSummary: .empty
        )
        #expect(GPATrendPoint.trend(for: report).map(\.semester.gpa) == [3.9])

        let picked = ["1141-P": "B", "1142-Q": "A+"]
        let trend = GPATrendPoint.trend(for: report.applying(picked))
        #expect(trend.map(\.semester.gpa) == [(4.0 * 3 + 3.0) / 4, 4.3])
        #expect(trend.allSatisfy { $0.semesterIsEstimate && $0.semester.classRank == nil })
        #expect(report.applying(picked).currentCredits == report.currentCredits)

        let withdrawn = GPATrendPoint.trend(for: report.applying(["1141-P": "withdrew", "1142-Q": "withdrew"]))
        #expect(withdrawn.map(\.semester.gpa) == [4.0])

        report.courses[1] = course("1141", "P", credits: 1, grade: "C")
        #expect(report.applying(picked).courses[1].manualGrade == nil)
        #expect(GPATrendPoint.trend(for: report.applying(picked))[0].semester.gpa == 3.9)
    }

    @Test("a grade picked in an earlier term makes the later cumulative GPAs estimates and leaves their terms as published")
    func manualGradeInAnEarlierTerm() {
        func ranking(_ term: String) -> SemesterRanking {
            let stats = RankingStats(classRank: 1, deptRank: 2, gpa: 4)
            return SemesterRanking(term: term, semester: stats, cumulative: stats)
        }
        let report = ScoreReport(
            student: "", currentTerm: "1142", rankings: ["1132", "1141", "1142"].map(ranking),
            courses: [
                course("1132", "A", credits: 3, grade: "A"), course("1141", "B", credits: 3, grade: "A"),
                pending("1141", "P", credits: 3), course("1142", "C", credits: 3, grade: "A"),
            ],
            creditSummary: .empty
        )
        #expect(GPATrendPoint.trend(for: report).allSatisfy { !$0.cumulativeIsEstimate && $0.cumulative.gpa == 4 })

        let trend = GPATrendPoint.trend(for: report.applying(["1141-P": "E"]))
        #expect(trend.map(\.semester.gpa) == [4, 2, 4])
        #expect(trend.map(\.semesterIsEstimate) == [false, true, false])
        #expect(trend.map(\.semester.classRank) == [1, nil, 1])
        #expect(trend.map(\.cumulative.gpa) == [4, 24.0 / 9, 3])
        #expect(trend.map(\.cumulativeIsEstimate) == [false, true, true])
        #expect(trend.map(\.cumulative.classRank) == [1, nil, nil])

        let semesters = GPATrendSeries(points: trend, scope: .semester)
        #expect(semesters.publishedRuns.map { $0.map(\.term) } == [["1132"], ["1142"]])
        #expect(semesters.provisionalSegments.map { $0.map(\.term) } == [["1132", "1141"], ["1141", "1142"]])
    }

    @Test("credits move from enrolled to earned as the grades of a term come, one failed or not counted to neither, until the school's table has them")
    func currentCredits() {
        func credits(enrolled: Double, _ now: [CourseGrade]) -> [Double] {
            var summary = CreditSummary.empty
            summary.earned.total = 60
            summary.enrolled.total = enrolled
            let past = course("1141", "A", credits: 3, grade: "A")
            let report = ScoreReport(
                student: "", currentTerm: "1142", rankings: [Self.ranked], courses: [past] + now, creditSummary: summary
            )
            return [report.currentCredits.earned.total, report.currentCredits.enrolled.total]
        }
        #expect(credits(enrolled: 5, [pending("1142", "P", credits: 3), pending("1142", "Q", credits: 2)]) == [60, 5])
        let some = [
            course("1142", "B", credits: 3, grade: "B"), course("1142", "D", credits: 2, grade: "D"),
            course("1142", "E", credits: 1, grade: "C", type: .notEarned), pending("1142", "P", credits: 4),
        ]
        #expect(credits(enrolled: 10, some) == [63, 4])
        #expect(credits(enrolled: 4, some) == [60, 4])
        let uncounted = [course("1142", "N", credits: 2, grade: "A", type: .notCounted), pending("1142", "P", credits: 3)]
        #expect(credits(enrolled: 5, uncounted) == [60, 3])
        let afterAFailedSummer = [
            course("113H", "S", credits: 3, grade: "E"), course("1142", "B", credits: 2, grade: "B"), pending("1142", "P", credits: 3),
        ]
        #expect(credits(enrolled: 5, afterAFailedSummer) == [62, 3])
        let afterAnUnrankedFailedSummer = [
            course("114H", "S", credits: 3, grade: "E"), course("1151", "B", credits: 2, grade: "B"), pending("1151", "P", credits: 3),
        ]
        #expect(credits(enrolled: 5, afterAnUnrankedFailedSummer) == [62, 3])
        #expect(credits(enrolled: 8, afterAnUnrankedFailedSummer) == [62, 3])
        #expect(credits(enrolled: 0, [course("1142", "W", credits: 3, grade: "二次退選", status: .withdrew)]) == [60, 0])
    }

    @Test("an estimated GPA ends with an asterisk, which VoiceOver reads as provisional")
    func estimateText() {
        #expect(GPAText(3.654, isEstimate: true).shown == "3.65*")
        #expect(GPAText(3.654, isEstimate: true).spoken == "3.65, " + String(localized: "score_gpa_provisional"))
        #expect(GPAText(4, isEstimate: false).shown == "4.00" && GPAText(4, isEstimate: false).spoken == "4.00")
        #expect(GPAText(nil, isEstimate: false).shown == "—")
    }
}
