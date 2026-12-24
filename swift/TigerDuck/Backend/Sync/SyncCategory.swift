import Defaults
import Foundation

/// What TigerSync carries. The raw value is what `Defaults` stores and what the backend's device row
/// calls its switch, as `sync_<raw value>`.
nonisolated enum SyncCategory: String, CaseIterable, Sendable, Defaults.Serializable {
    case courses
    case courseColors = "course_colors"
    case courseNames = "course_names"
    case assignments

    var choice: Defaults.Key<Bool> {
        switch self {
        case .courses, .courseColors, .courseNames: .syncCourses
        case .assignments: .syncAssignments
        }
    }
}

nonisolated extension Set<SyncCategory> {
    var logged: [String] { map(\.rawValue).sorted() }
}
