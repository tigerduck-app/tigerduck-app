import SwiftUI

enum AssignmentStatus: Sendable, nonisolated Equatable {
    case pending
    case submitted
    case submittedLate
    case overdueAcceptable
    case overdueRejected
    case archived
}

extension AssignmentStatus {
    var badgeLabel: String? {
        switch self {
        case .pending: return nil
        case .submitted: return String(localized: "assignment_status_submitted")
        case .submittedLate: return String(localized: "assignment_status_submitted_late")
        case .overdueAcceptable: return String(localized: "assignment_status_overdue")
        case .overdueRejected: return String(localized: "assignment_status_overdue_rejected")
        case .archived: return String(localized: "assignment_filter_ignored")
        }
    }

    var tint: Color {
        switch self {
        case .pending: return .secondary
        case .submitted: return .green
        case .submittedLate: return .orange
        case .overdueAcceptable, .overdueRejected: return .badgeRed
        case .archived: return .secondary
        }
    }

    var textColor: Color {
        switch self {
        case .pending, .archived: .secondary
        case .submitted: TigerDuckTheme.Tint.green
        case .submittedLate: TigerDuckTheme.Tint.orange
        case .overdueAcceptable, .overdueRejected: .badgeRedText
        }
    }

    var usesEmphasis: Bool {
        self == .overdueRejected
    }
}
