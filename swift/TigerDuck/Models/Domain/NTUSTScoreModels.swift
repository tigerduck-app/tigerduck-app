import Foundation
import TigerDuckCore

struct ScoreReport: Codable, Equatable, Sendable {
    var student: String
    var currentTerm: String
    var rankings: [SemesterRanking]
    var courses: [CourseGrade]
    var creditSummary: CreditSummary

    nonisolated static let empty = ScoreReport(
        student: "",
        currentTerm: "",
        rankings: [],
        courses: [],
        creditSummary: .empty
    )
}

struct SemesterRanking: Codable, Equatable, Sendable, Identifiable {
    var term: String
    var semester: RankingStats
    var cumulative: RankingStats

    var id: String { term }
}

struct RankingStats: Codable, Equatable, Sendable {
    var classRank: Int?
    var deptRank: Int?
    var gpa: Double?
}

struct GPATrendPoint: Equatable, Sendable, Identifiable {
    var term: String
    var semester: RankingStats
    var cumulative: RankingStats
    var semesterIsEstimate = false
    var cumulativeIsEstimate = false

    var id: String { term }

    init(ranking: SemesterRanking) {
        term = ranking.term
        semester = ranking.semester
        cumulative = ranking.cumulative
    }

    private init?(term: String, courses: [CourseGrade], coursesSoFar: [CourseGrade]) {
        guard let gpa = NTUSTGradePoints.gpa(of: courses) else { return nil }
        self.term = term
        semester = RankingStats(gpa: gpa)
        cumulative = RankingStats()
        semesterIsEstimate = courses.contains { $0.status == .pending }
        computeCumulative(of: coursesSoFar)
    }

    private mutating func computeCumulative(of coursesSoFar: [CourseGrade]) {
        cumulative = RankingStats(gpa: NTUSTGradePoints.gpa(of: coursesSoFar))
        cumulativeIsEstimate = coursesSoFar.contains { $0.status == .pending }
    }

    static func trend(for report: ScoreReport) -> [GPATrendPoint] {
        let coursesByTerm = Dictionary(grouping: report.courses, by: \.term)
        let rankings = Dictionary(report.rankings.map { ($0.term, $0) }, uniquingKeysWith: { first, _ in first })
        return Set(coursesByTerm.keys).union(rankings.keys).sorted(by: AcademicTerm.precedes).compactMap { term in
            let courses = coursesByTerm[term] ?? []
            let coursesSoFar = report.courses.filter { !AcademicTerm.precedes(term, $0.term) }
            guard let ranking = rankings[term], ranking.semester.gpa != nil, !courses.contains(where: { $0.manualGrade != nil }) else {
                return GPATrendPoint(term: term, courses: courses, coursesSoFar: coursesSoFar)
            }
            var point = GPATrendPoint(ranking: ranking)
            if coursesSoFar.contains(where: { $0.manualGrade != nil }) { point.computeCumulative(of: coursesSoFar) }
            return point
        }
    }
}

extension ScoreReport {
    func applying(_ manualGrades: [String: String]) -> ScoreReport {
        var report = self
        for index in courses.indices where courses[index].status == .pending {
            report.courses[index].manualGrade = manualGrades[courses[index].manualGradeKey].flatMap(ManualGrade.init)
        }
        return report
    }

    /// The school's table keeps a course under enrolled after its grade came, until the term is ranked.
    /// A summer term may get no ranking, so an enrolled total below the grades' credits is the latest terms'.
    var currentCredits: CreditSummary {
        let lastRanked = rankings.filter { $0.semester.gpa != nil }.map(\.term).max(by: AcademicTerm.precedes)
        let graded = courses.filter { course in
            (course.status == .graded || course.status == .passed)
                && lastRanked.map { AcademicTerm.precedes($0, course.term) } ?? true
        }
        let pending = Self.credits(of: courses.filter { $0.status == .pending })
        let moved = min(creditSummary.enrolled.total - pending, Self.credits(of: graded))
        guard moved > 0 else { return creditSummary }
        var credits = creditSummary
        credits.enrolled.total -= moved
        let isUnearned = { (course: CourseGrade) in course.isFailed || course.creditType == .notCounted }
        let latestFirst = graded.sorted {
            $0.term == $1.term ? isUnearned($0) && !isUnearned($1) : AcademicTerm.precedes($1.term, $0.term)
        }
        var left = moved
        for course in latestFirst {
            let moving = min(left, course.credits ?? 0)
            left -= moving
            if !isUnearned(course) { credits.earned.total += moving }
        }
        return credits
    }

    private static func credits(of courses: [CourseGrade]) -> Double {
        courses.reduce(0) { $0 + ($1.credits ?? 0) }
    }
}

nonisolated enum ManualGrade: String, Codable, CaseIterable, Sendable {
    case aPlus = "A+", a = "A", aMinus = "A-"
    case bPlus = "B+", b = "B", bMinus = "B-"
    case cPlus = "C+", c = "C", cMinus = "C-"
    case d = "D", e = "E", x = "X"
    case withdrew

    var label: String { self == .withdrew ? String(localized: "score_grade_withdrew") : rawValue }
}

struct CourseGrade: Codable, Equatable, Sendable, Identifiable {
    var index: Int?
    var term: String
    var code: String
    var name: String
    /// Fractional: NTUST issues half credits.
    var credits: Double?
    var creditType: CreditType
    var grade: String
    var status: GradeStatus
    var remark: String
    var geDimension: String?
    var distanceLearning: Bool
    var manualGrade: ManualGrade?

    var id: String { "\(term)-\(code)-\(index ?? -1)" }
    var manualGradeKey: String { "\(term)-\(code)" }

    /// The grade the school gave, as the app shows it; nil while there is none.
    var finalGrade: String? {
        switch status {
        case .pending, .unknown: nil
        case .withdrew: String(localized: "score_grade_withdrew")
        case .exempted: String(localized: "score_grade_exempted")
        case .passed:
            isPassStatusPassed ? String(localized: "score_grade_passed") : String(localized: "score_grade_failed")
        case .graded: grade
        }
    }

    /// The grade as the score pages show it: a pending one as the student set it by hand.
    var shownGrade: String {
        if let finalGrade { return finalGrade }
        return status == .pending ? manualGrade?.label ?? String(localized: "score_grade_pending") : grade.orDash
    }

    /// The pass mark is C-, except for a graduate student, whose failed course the school's table
    /// writes with its credits in brackets.
    var isFailed: Bool {
        if creditType == .notEarned { return true }
        if status == .passed { return !isPassStatusPassed }
        return NTUSTGradePoints.points(forGrade: grade).map { $0 < 1.7 } ?? false
    }

    /// The school backend returns pass/fail as Chinese text whatever the UI
    /// language, so this must be derived from raw payload values rather than
    /// UI localization.
    var isPassStatusPassed: Bool {
        let normalized = grade.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized.isEmpty { return true }

        let failedMarkers: Set<String> = ["不通過", "未通過", "FAIL", "FAILED"]
        if failedMarkers.contains(normalized.uppercased()) || failedMarkers.contains(normalized) {
            return false
        }
        return true
    }
}

enum CreditType: String, Codable, Equatable, Sendable, CaseIterable {
    case normal
    case educationProgram = "education_program"
    case notCounted = "not_counted"
    case notRequired = "not_required"
    case notEarned = "not_earned"
    case unknown
}

enum GradeStatus: String, Codable, Equatable, Sendable, CaseIterable {
    case graded
    case pending
    case passed
    case withdrew
    case exempted
    case unknown
}

struct CreditSummary: Codable, Equatable, Sendable {
    var earned: CreditBreakdown
    var enrolled: CreditBreakdown
    var total: CreditBreakdown

    nonisolated static let empty = CreditSummary(
        earned: .zero, enrolled: .zero, total: .zero
    )
}

struct CreditBreakdown: Codable, Equatable, Sendable {
    var inPerson: Double
    var distance: Double
    var total: Double

    nonisolated static let zero = CreditBreakdown(inPerson: 0, distance: 0, total: 0)
}
