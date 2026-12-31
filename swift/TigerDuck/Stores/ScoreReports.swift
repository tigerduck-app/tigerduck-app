import Foundation

struct ScoreReports {
    var indicator: any LoadingIndicator = NTUSTSessionManager.shared
    var stored: (_ studentId: String) -> (report: ScoreReport, cachedAt: Date)? = {
        NTUSTScoreService.cachedScoreReport(studentId: $0)
    }

    /// Goes up with each report kept here, for a screen that shows a grade meanwhile.
    static var revision: Int { NTUSTScoreService.cachedReportRevision }

    func cached(studentId: String) -> (report: ScoreReport, cachedAt: Date)? {
        stored(studentId)
    }

    /// The grade the school gave `courseNo` in `semester`, as the report last read here has it.
    func finalGrade(of courseNo: String, in semester: String, studentId: String) -> String? {
        stored(studentId)?.report.courses.last { $0.term == semester && $0.code == courseNo }?.finalGrade
    }

    func fetch(
        studentId: String, password: String, force: Bool, postsPassword: Bool = true, for signIn: SignIn
    ) async throws -> (report: ScoreReport, cachedAt: Date) {
        try await NTUSTScoreService.fetchScoreReport(
            session: NTUSTSessionManager.shared.session,
            studentId: studentId,
            password: password,
            forceRefresh: force,
            postsPassword: postsPassword,
            for: signIn
        )
    }
}
