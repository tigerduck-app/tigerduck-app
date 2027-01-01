import SwiftUI

enum ScoreColor {
    static func grade(_ grade: String) -> Color {
        let upper = grade.uppercased()
        if upper.hasPrefix("A") { return TigerDuckTheme.Tint.green }
        if upper.hasPrefix("B") { return TigerDuckTheme.Tint.blue }
        if upper.hasPrefix("C") { return TigerDuckTheme.Tint.yellow }
        if upper.hasPrefix("D") || upper.hasPrefix("E") || upper.hasPrefix("F") {
            return TigerDuckTheme.Tint.coral
        }
        return Color.textPrimary
    }

    static func of(_ course: CourseGrade) -> Color {
        switch course.status {
        case .pending: course.manualGrade.map(manual) ?? TigerDuckTheme.Tint.grey
        case .withdrew: TigerDuckTheme.Tint.grey
        case .exempted: TigerDuckTheme.Tint.skyBlue
        case .passed: course.isPassStatusPassed ? TigerDuckTheme.Tint.teal : TigerDuckTheme.Tint.red
        case .graded: grade(course.grade)
        case .unknown: Color.textSecondary
        }
    }

    static func manual(_ grade: ManualGrade) -> Color {
        grade == .withdrew ? TigerDuckTheme.Tint.grey : self.grade(grade.rawValue)
    }
}
