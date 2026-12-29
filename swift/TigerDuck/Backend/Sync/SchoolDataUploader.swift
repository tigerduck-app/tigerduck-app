import Defaults
import Foundation
import os

@MainActor
protocol SchoolDataBackend: AnyObject {
    func uploadCoursesIfChanged(
        _ request: PushAPI.CourseUploadRequest, semester: String, resend: Bool, addedAt: EditTime?,
        for signIn: SignIn, while wanted: @escaping @MainActor () -> Bool
    ) async throws -> Bool
    func uploadAssignmentsIfChanged(
        _ request: PushAPI.AssignmentUploadRequest, for signIn: SignIn, while wanted: @escaping @MainActor () -> Bool
    ) async throws -> Bool
    func uploadDepartmentIfChanged(
        _ name: String, for signIn: SignIn, while wanted: @escaping @MainActor () -> Bool
    ) async throws -> Bool
}

extension PushCoordinator: SchoolDataBackend {}

@MainActor
final class SchoolDataUploader {
    private let target: FirstPullGate
    private let backend: any SchoolDataBackend
    private let policy: () -> SyncPolicy
    private let withdrawn: (_ semester: String) -> [SDCourse]
    var owesCourseCheck: () -> Bool = { false }

    private var uploadsCourses: Bool { policy().uploadsCourses && !owesCourseCheck() }
    private var uploadsAssignments: Bool { policy().uploadsAssignments }

    init(
        target: FirstPullGate, backend: any SchoolDataBackend,
        policy: @escaping () -> SyncPolicy = { .current },
        withdrawn: @escaping (_ semester: String) -> [SDCourse] = {
            WithdrawnCourseStore.shared.loadShown(semester: $0)
        }
    ) {
        self.target = target
        self.backend = backend
        self.policy = policy
        self.withdrawn = withdrawn
    }

    func uploadCourses(
        _ courses: [SDCourse], semester: String, asRoster: Bool = false, resend: Bool = false, for signIn: SignIn
    ) {
        guard uploadsCourses else { return }
        let request = Self.courseUploadRequest(
            courses, semester: semester, rosterTerms: asRoster ? [semester] : nil, withdrawn: withdrawn(semester)
        )
        let backend = backend
        Task { [weak self] in
            await self?.sendUpload("uploadCourses \(semester)", allowedBy: \.uploadsCourses, for: signIn) { wanted in
                try await backend.uploadCoursesIfChanged(
                    request, semester: semester, resend: resend, addedAt: nil, for: signIn, while: wanted
                )
            }
        }
    }

    static func addedCourseUpload(
        semester: String, courseNo: String, courses: CourseStore = .shared
    ) -> PushAPI.CourseUploadRequest? {
        let shown = CanonicalCourseProvider(courses: courses).currentCourses(semester: semester)
        guard let course = shown.first(where: { $0.courseNo == courseNo }) else { return nil }
        return courseUploadRequest([course], semester: semester)
    }

    func uploadAssignments(_ request: PushAPI.AssignmentUploadRequest, for signIn: SignIn) {
        guard uploadsAssignments else { return }
        let backend = backend
        Task { [weak self] in
            await self?.sendUpload("uploadAssignments", allowedBy: \.uploadsAssignments, for: signIn) { wanted in
                try await backend.uploadAssignmentsIfChanged(request, for: signIn, while: wanted)
            }
        }
    }

    /// Goes under the class table's switch, with which the backend deletes it.
    func uploadDepartment(for signIn: SignIn) {
        guard uploadsCourses, signIn.isCurrent, let name = Defaults[.schoolDepartment]?.name else { return }
        let backend = backend
        Task { [weak self] in
            await self?.sendUpload("uploadDepartment", allowedBy: \.uploadsCourses, for: signIn) { wanted in
                try await backend.uploadDepartmentIfChanged(name, for: signIn, while: wanted)
            }
        }
    }

    /// Goes under the class table's switch, without which the backend holds no course to read.
    func reportMoodleNotifications(for signIn: SignIn) {
        guard uploadsCourses, signIn.isCurrent else { return }
        Task { [weak self] in
            await self?.sendUpload("reportMoodleNotifications", allowedBy: \.uploadsCourses, for: signIn) { wanted in
                try await MoodleReports.sendIfDue(for: signIn, while: wanted)
            }
        }
    }

    private func sendUpload(
        _ label: String,
        allowedBy switches: KeyPath<SchoolDataUploader, Bool>,
        for signIn: SignIn,
        _ send: (_ wanted: @escaping @MainActor () -> Bool) async throws -> Bool
    ) async {
        let wanted: @MainActor () -> Bool = { [weak self] in self?[keyPath: switches] == true }
        guard signIn.isCurrent, wanted(), await target.waitForPull(signIn) == .pulled, wanted() else { return }
        do {
            let sent = try await send(wanted)
            AppLogger.sync.info("\(label, privacy: .public): \(sent ? "sent" : "skipped", privacy: .public)")
        } catch {
            AppLogger.sync.error("\(label, privacy: .public) failed: \(error, privacy: .private)")
        }
    }

    static func courseUploadRequest(
        _ courses: [SDCourse],
        semester: String,
        rosterTerms: [String]? = nil,
        withdrawn: [SDCourse] = []
    ) -> PushAPI.CourseUploadRequest {
        PushAPI.CourseUploadRequest(
            courses: uploadEntries(courses, semester: semester), completeRosterTerms: rosterTerms,
            withdrawnCourses: withdrawn.isEmpty && rosterTerms == nil ? nil : uploadEntries(withdrawn, semester: semester)
        )
    }

    private static func uploadEntries(_ courses: [SDCourse], semester: String) -> [PushAPI.CourseUploadEntry] {
        courses.map { c in
            PushAPI.CourseUploadEntry(
                semester: semester,
                courseNo: c.courseNo,
                courseName: c.courseName,
                courseNameEn: nil,
                moodleId: c.moodleIdNumber,
                credits: c.credits > 0 ? c.credits : nil,
                classroom: c.classroom.isEmpty ? nil : c.classroom,
                instructors: c.instructor.isEmpty ? [] : [c.instructor],
                scheduleJson: c.schedule.isEmpty ? nil : Dictionary(uniqueKeysWithValues: c.schedule.map { ("\($0.key)", $0.value) }),
                classroomMap: c.classroomMap.isEmpty ? nil : c.classroomMap
            )
        }
    }
}
