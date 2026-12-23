import Defaults
import Foundation

nonisolated struct SyncPolicy: Equatable, Sendable {
    let cloudSyncEnabled: Bool
    let switchedOn: Set<SyncCategory>
    let pendingChecks: Set<SyncCategory>

    static var current: SyncPolicy {
        SyncPolicy(
            cloudSyncEnabled: Defaults[.cloudSyncEnabled],
            switchedOn: switchedOnNow,
            pendingChecks: Defaults[.pendingConflictCategories]
        )
    }

    /// The other categories hang on the class table: without it none is on, whatever its stored choice.
    static var switchedOnNow: Set<SyncCategory> {
        Defaults[.syncCourses] ? Set(SyncCategory.allCases.filter { Defaults[$0.choice] }) : []
    }

    static var syncsAssignments: Bool { switchedOnNow.contains(.assignments) }

    var uploadsCourses: Bool {
        cloudSyncEnabled && switchedOn.contains(.courses)
    }

    var uploadsAssignments: Bool {
        uploadsCourses && switchedOn.contains(.assignments)
    }

    var sendsAssignmentMarks: Bool {
        switchedOn.contains(.assignments) && !pendingChecks.contains(.assignments)
    }

    var sendsCourseIgnores: Bool {
        sendsAssignmentMarks && switchedOn.contains(.courses)
    }

    func sendsCourseOverride(_ category: SyncCategory) -> Bool {
        switchedOn.contains(category) && !pendingChecks.contains(category)
    }

    func categoriesTaken(marksLeftFor reason: MarksLeftReason?) -> Set<SyncCategory> {
        let holdsCourseOverrides = pendingChecks.contains(.courseColors) || pendingChecks.contains(.courseNames)
        return switchedOn.filter { category in
            switch category {
            case .assignments: reason == nil || reason == .uploadedLocalMarks
            case .courseColors, .courseNames: !holdsCourseOverrides
            case .courses: !pendingChecks.contains(category)
            }
        }
    }

    nonisolated enum MarksLeftReason: String, Sendable {
        case switchedOff = "Assignments sync is off"
        case conflictCheckPending = "conflict check pending"
        case uploadedLocalMarks = "local marks just uploaded"
        case editedDuringFetch = "local edit during fetch"
    }

    static func reasonToLeaveMarks(
        syncsMarks: Bool,
        conflictCheckPending: Bool,
        uploadedLocalMarks: Bool,
        editedDuringFetch: Bool
    ) -> MarksLeftReason? {
        if !syncsMarks { return .switchedOff }
        if conflictCheckPending { return .conflictCheckPending }
        if uploadedLocalMarks { return .uploadedLocalMarks }
        if editedDuringFetch { return .editedDuringFetch }
        return nil
    }
}
