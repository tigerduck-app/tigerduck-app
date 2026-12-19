import Foundation
import TigerDuckCore

nonisolated enum ScoreTermName {
    /// The school year and semester, as the score page heads a term, or the code when it is not a term.
    static func long(_ code: String) -> String {
        guard let (year, semester) = parts(code) else { return code }
        return String(format: String(localized: "score_academic_year_semester"), year, semester)
    }

    /// The year and semester joined by a hyphen, as the GPA summary shows a term.
    static func short(_ code: String) -> String {
        guard let (year, semester) = parts(code) else { return code }
        return "\(year)-\(semester)"
    }

    private static func parts(_ code: String) -> (String, String)? {
        guard case let (year, semester)? = AcademicTerm.displayParts(of: code) else { return nil }
        switch semester {
        case "1": return (year, String(localized: "score_semester_first_short"))
        case "2": return (year, String(localized: "score_semester_second_short"))
        default: return (year, semester)
        }
    }
}
