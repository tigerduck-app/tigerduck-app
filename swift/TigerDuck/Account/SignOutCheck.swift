import Defaults
import Foundation

@MainActor
struct SignOutCheck {
    let app: AppEnvironment

    nonisolated static func retriesDepartingUnregister(onboarded: Bool, signedIn: Bool, keptOn: [URL], backend: URL) -> Bool {
        onboarded && keptOn.contains { AuthTokenManager.retriesKeptSession(on: $0, signedIn: signedIn, backend: backend) }
    }

    func deletesUnsyncedData() async -> Bool {
        let unsent = await app.cloudSyncCoordinator.holdsUnsentEdits() || app.pushCoordinator.holdsUnsentCourseUploads
            || !AcademicCalendarStore.shared.unacknowledgedHolidayIDs.isEmpty || PenPalPreferences.shared.hasUnsentChanges
            || Self.clubChangesAreUnsent(for: app.authService.session.currentSignIn)
            || (app.cloudSyncEnabled && Self.displayChoicesAreUnsent)
        return Self.signOutDeletesUnsyncedData(
            heldSignOutData(),
            cloudSyncEnabled: app.cloudSyncEnabled,
            switchedOn: SyncConflicts.switchedOnCategories(),
            synced: Defaults[.categoriesSyncedOnce],
            pendingChecks: Defaults[.pendingConflictCategories],
            unsent: unsent
        )
    }

    /// The demo account marks its club changes unsent too, and never sends them.
    static func clubChangesAreUnsent(for signIn: SignIn) -> Bool {
        !signIn.isDemo && ClubSubscriptions.shared.hasUnsentChanges
    }

    /// The display settings and layouts stay on the device for the same student's return; a
    /// change the backend has not taken is lost once anyone else signs in.
    private static var displayChoicesAreUnsent: Bool {
        ScheduleDisplay.shared.box.hasUnsentChanges || HomeArrangement.shared.box.hasUnsentChanges
    }

    func leavesSyncedDataOnThisEndpoint() -> Bool {
        Self.signOutLeavesSyncedData(
            heldSignOutData(),
            cloudSyncEnabled: app.cloudSyncEnabled,
            switchedOn: SyncConflicts.switchedOnCategories(),
            synced: Defaults[.categoriesSyncedOnce],
            pendingChecks: Defaults[.pendingConflictCategories]
        )
    }

    private func heldSignOutData() -> SignOutData {
        let cache = CourseStore.shared
        let marks = AssignmentStore.shared
        let names = cache.loadCourseCustomNames()
        let userAdded = cache.loadUserAddedCourses()
        return SignOutData(
            courses: !userAdded.isEmpty || !cache.loadDeletedCourseNos().isEmpty,
            courseNames: names.values.contains { !$0.isEmpty },
            localOnlyCourseNames: Self.holdsLocalOnlyCourseNames(
                names, courses: userAdded + SemesterCatalog.availableSemesters().flatMap { cache.loadCourses(semester: $0) }
            ),
            courseColors: !CourseColorStore.shared.files.loadPickedCourseColors().isEmpty,
            assignmentMarks: !marks.loadArchivedAssignmentIds().isEmpty
                || !marks.loadLocallyCompletedAssignmentIds().isEmpty,
            ignoredCourses: !marks.loadIgnoredAssignmentCourses().isEmpty,
            holidays: !AcademicCalendarStore.shared.optedInHolidayIDs.isEmpty
        )
    }

    static func holdsLocalOnlyCourseNames(_ names: [String: [String: String]], courses: [SDCourse]) -> Bool {
        let syncingNames = Set(courses.filter(\.syncsCourseName).map(\.courseNo))
        let held = Set(courses.map(\.courseNo))
        return names.contains { !$0.value.isEmpty && held.contains($0.key) && !syncingNames.contains($0.key) }
    }

    nonisolated struct SignOutData {
        var courses = false
        var courseNames = false
        var localOnlyCourseNames = false
        var courseColors = false
        var assignmentMarks = false
        var ignoredCourses = false
        var holidays = false

        var categoriesNeeded: [(held: Bool, categories: Set<SyncCategory>)] {
            [
                (courses, [.courses]),
                (courseNames, [.courseNames]),
                (courseColors, [.courseColors]),
                (assignmentMarks, [.assignments]),
                (ignoredCourses, [.assignments, .courses]),
            ]
        }
    }

    nonisolated static func signOutDeletesUnsyncedData(
        _ data: SignOutData,
        cloudSyncEnabled: Bool,
        switchedOn: Set<SyncCategory>,
        synced: Set<SyncCategory>,
        pendingChecks: Set<SyncCategory>,
        unsent: Bool
    ) -> Bool {
        let kept = cloudSyncEnabled ? switchedOn.intersection(synced).subtracting(pendingChecks) : []
        return unsent || data.localOnlyCourseNames || (data.holidays && !cloudSyncEnabled)
            || data.categoriesNeeded.contains { $0.held && !$0.categories.isSubset(of: kept) }
    }

    nonisolated static func signOutLeavesSyncedData(
        _ data: SignOutData,
        cloudSyncEnabled: Bool,
        switchedOn: Set<SyncCategory>,
        synced: Set<SyncCategory>,
        pendingChecks: Set<SyncCategory>
    ) -> Bool {
        guard cloudSyncEnabled else { return false }
        let kept = switchedOn.intersection(synced).subtracting(pendingChecks)
        return data.holidays || data.categoriesNeeded.contains { $0.held && $0.categories.isSubset(of: kept) }
    }
}

extension SDCourse {
    var syncsCourseName: Bool { moodleIdNumber != nil }
}
