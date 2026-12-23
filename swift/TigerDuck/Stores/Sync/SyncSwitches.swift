import Defaults
import SwiftUI

nonisolated enum SyncSwitch: Sendable {
    case tigerSync, courses, courseColors, courseNames, assignments

    /// These hang on the class table and go with it, their own choices kept.
    static let underCourses: [SyncSwitch] = [.courseColors, .courseNames, .assignments]

    var nameKey: LocalizedStringResource {
        switch self {
        case .tigerSync: "sync_courses_toggle"
        case .courses: "cloud_sync_class_table"
        case .courseColors: "cloud_sync_course_colours"
        case .courseNames: "cloud_sync_custom_course_names"
        case .assignments: "cloud_sync_assignments"
        }
    }

    var category: SyncCategory? {
        switch self {
        case .tigerSync: nil
        case .courses: .courses
        case .courseColors: .courseColors
        case .courseNames: .courseNames
        case .assignments: .assignments
        }
    }

    var pausesPenPals: PenPalPausingSwitch? {
        switch self {
        case .tigerSync: .tigerSync
        case .courses: .courses
        case .courseColors, .courseNames, .assignments: nil
        }
    }
}

/// Stores the TigerSync choices and does what a flip of one needs: a category that starts to sync
/// again is checked against the server first, and the backend hears the device's switches.
@MainActor
struct SyncSwitches {
    let app: AppEnvironment
    let signIn: SignIn

    var tigerSync: Binding<Bool> {
        Binding(get: { app.cloudSyncEnabled }, set: { set(.tigerSync, to: $0) })
    }

    func set(_ sync: SyncSwitch, to on: Bool) {
        set([sync], to: on)
    }

    func set(_ switches: [SyncSwitch], to on: Bool) {
        let categories = switches.compactMap(\.category)
        let synced = { app.cloudSyncEnabled ? SyncPolicy.switchedOnNow : [] }
        let before = synced()
        for category in categories { Defaults[category.choice] = on }
        if switches.contains(.tigerSync) { app.cloudSyncSwitch.wrappedValue = on }

        let startsToSync = synced().subtracting(before)
        if !startsToSync.isEmpty {
            startsToSync.forEach(app.conflicts.markCategoryReenabled)
            app.conflicts.checkPendingConflicts()
        }
        guard !categories.isEmpty else { return }
        let sent = app.pushSchedule.pushSyncPreferences()
        if categories.contains(.courses) { readPenPals(after: sent) }
    }

    /// The backend pauses and resumes pen pals by this device's course switch, once it holds it.
    private func readPenPals(after sent: Task<Void, Never>) {
        guard ImportedClassTableStore.shared.hasPenPals else { return }
        SchoolRefresh.penPals(for: signIn, after: sent)
    }
}
