import Foundation

nonisolated enum MoodleAssignmentService {
    static let commentsFunction = "core_comment_get_comments"
    static let groupsFunction = "core_group_get_course_user_groups"
    static let statusFunction = "mod_assign_get_submission_status"

    /// Asks only for the courses where the user can submit, so Moodle leaves out a course they
    /// are a TA in, whose assignments they grade
    /// (https://github.com/tigerduck-app/tigerduck-app/issues/209).
    static func fetchAssignments(
        courseIds: [Int],
        tokens: MoodleWebserviceClient.TokenSource,
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL
    ) async throws -> [MoodleAssignmentRecord] {
        guard !courseIds.isEmpty else { return [] }
        return try await MoodleWebserviceClient.withRenewingToken(tokens) { token in
            let answers = await concurrentMap(courseIds.grouped(into: maxConcurrentRequests)) { ids in
                do {
                    return Result<_, any Error>.success(try await MoodleWebserviceClient.call(
                        "mod_assign_get_assignments",
                        params: ids.enumerated().map { ("courseids[\($0.offset)]", String($0.element)) }
                            + [("capabilities[0]", "mod/assign:submit")],
                        token: token,
                        as: RawAssignmentsResponse.self,
                        session: session,
                        siteURL: siteURL
                    ).toRecords())
                } catch {
                    return .failure(error)
                }
            }
            return try answers.flatMap { try $0.get() }
        }
    }

    /// Leaves out an assignment whose status Moodle refused.
    static func fetchSubmissionStatuses(assignIds: [Int], for signIn: SignIn) async throws -> [Int: MoodleSubmissionStatus] {
        try await MoodleWebserviceClient.withRenewingToken(.keychain(for: signIn)) { token in
            let userId = try await MoodleSiteInfoService.shared.userId(token: token, for: signIn)
            return try await submissionStatuses(assignIds: assignIds, userId: userId, token: token)
        }
    }

    static func submissionStatuses(
        assignIds: [Int],
        userId: Int,
        token: String,
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL
    ) async throws -> [Int: MoodleSubmissionStatus] {
        let answers = try await MoodleWebserviceClient.callTogether(
            statusFunction,
            arguments: assignIds.map { ["assignid": $0, "userid": userId] },
            token: token,
            as: RawSubmissionStatusResponse.self,
            session: session,
            siteURL: siteURL
        )
        return Dictionary(
            zip(assignIds, answers).compactMap { id, answer in answer.map { (id, $0.toMoodleSubmissionStatus(assignId: id)) } },
            uniquingKeysWith: { first, _ in first }
        )
    }

    static func submission(assignId: Int, for signIn: SignIn) async throws -> MoodleAssignmentSubmission {
        try await MoodleWebserviceClient.withRenewingToken(.keychain(for: signIn)) { token in
            let userId = try await MoodleSiteInfoService.shared.userId(token: token, for: signIn)
            return try await MoodleWebserviceClient.call(
                statusFunction,
                params: [("assignid", String(assignId)), ("userid", String(userId))],
                token: token,
                as: RawSubmissionStatusResponse.self
            ).submission
        }
    }

    static let commentPageLimit = 10

    /// Moodle keeps a submission's comments on the assignment's module, under the submission's
    /// record, and answers a page at a time, newest first, with the total in `count`.
    static func comments(
        cmid: Int,
        submissionId: Int,
        token: String,
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL
    ) async throws -> [MoodleSubmissionComment] {
        func page(_ number: Int) async throws -> RawComments {
            try await MoodleWebserviceClient.call(
                commentsFunction,
                params: [
                    ("contextlevel", "module"),
                    ("instanceid", String(cmid)),
                    ("component", "assignsubmission_comments"),
                    ("itemid", String(submissionId)),
                    ("area", "submission_comments"),
                    ("page", String(number)),
                ],
                token: token,
                as: RawComments.self,
                session: session,
                siteURL: siteURL
            )
        }
        return try await CommentPager(page: page).oldestFirst()
    }

    static func groups(
        courseId: Int,
        userId: Int,
        token: String,
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL
    ) async throws -> [Int: String] {
        let groups = try await MoodleWebserviceClient.call(
            groupsFunction,
            params: [("courseid", String(courseId)), ("userid", String(userId))],
            token: token,
            as: RawGroups.self,
            session: session,
            siteURL: siteURL
        ).groups
        return Dictionary(
            groups.map { ($0.id, MoodleHTMLText.plainText(fromHTML: $0.name)) },
            uniquingKeysWith: { first, _ in first }
        )
    }
}

nonisolated private struct RawAssignmentsResponse: Decodable, Sendable {
    struct Course: Decodable {
        let id: Int
        let assignments: [Assignment]

        struct Assignment: Decodable {
            let id: Int
            let cmid: Int
            let name: String
            let duedate: Int
            let cutoffdate: Int?
            let allowsubmissionsfromdate: Int
            let intro: String?
            let introattachments: [MoodleRawFile]?
            let nosubmissions: Int
            let teamsubmission: Int?
            let timemodified: Int?
        }
    }

    let courses: [Course]

    func toRecords() -> [MoodleAssignmentRecord] {
        courses.flatMap { course in
            course.assignments.map { assignment in
                MoodleAssignmentRecord(
                    assignId: assignment.id,
                    cmId: assignment.cmid,
                    courseId: course.id,
                    name: assignment.name,
                    dueDate: assignment.duedate > 0
                        ? Date(timeIntervalSince1970: TimeInterval(assignment.duedate))
                        : nil,
                    cutoffDate: {
                        guard let cd = assignment.cutoffdate, cd > 0 else { return nil }
                        return Date(timeIntervalSince1970: TimeInterval(cd))
                    }(),
                    allowSubmissionsFromDate: assignment.allowsubmissionsfromdate > 0
                        ? Date(timeIntervalSince1970: TimeInterval(assignment.allowsubmissionsfromdate))
                        : nil,
                    intro: assignment.intro ?? "",
                    noSubmissions: assignment.nosubmissions != 0,
                    introAttachments: (assignment.introattachments ?? []).compactMap(\.model),
                    teamSubmission: (assignment.teamsubmission ?? 0) != 0,
                    modified: assignment.timemodified.flatMap { $0 > 0 ? Date(timeIntervalSince1970: TimeInterval($0)) : nil }
                )
            }
        }
    }
}

nonisolated struct RawSubmissionStatusResponse: Decodable, Sendable {
    struct LastAttempt: Decodable {
        let submission: Submission?
        let teamsubmission: Submission?
        let gradingstatus: String?
        let submissiongroup: Int?
        let extensionduedate: Int?

        struct Submission: Decodable {
            let id: Int?
            let status: String?
            let timemodified: Int?
            let plugins: [Plugin]?
        }

        struct Plugin: Decodable {
            let type: String?
            let fileareas: [FileArea]?
            let editorfields: [EditorField]?
        }

        struct FileArea: Decodable {
            let files: [MoodleRawFile]?
        }

        struct EditorField: Decodable {
            let text: String?
        }
    }

    let lastattempt: LastAttempt?
    let feedback: Feedback?

    /// Moodle sends `gradefordisplay` and `gradeddate` as null without a grade, and the plugins
    /// only with the grader's record.
    struct Feedback: Decodable {
        let gradefordisplay: String?
        let gradeddate: Int?
        let plugins: [LastAttempt.Plugin]?
    }

    private enum CodingKeys: String, CodingKey {
        case lastattempt, feedback
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        lastattempt = try container.decodeIfPresent(LastAttempt.self, forKey: .lastattempt)
        feedback = try? container.decodeIfPresent(Feedback.self, forKey: .feedback)
    }

    /// A team assignment reports the group's status in `teamsubmission`, so a teammate's
    /// submission leaves the student's own `submission` unsubmitted or without a status.
    private var attempt: LastAttempt.Submission? {
        let own = lastattempt?.submission
        let team = lastattempt?.teamsubmission
        return team?.status == "submitted" || own?.status == nil ? team ?? own : own
    }

    func toMoodleSubmissionStatus(assignId: Int) -> MoodleSubmissionStatus {
        let rawTime = attempt?.timemodified ?? 0
        let submittedAt: Date? = rawTime > 0
            ? Date(timeIntervalSince1970: TimeInterval(rawTime))
            : nil
        return MoodleSubmissionStatus(
            assignId: assignId,
            submissionStatus: attempt?.status,
            gradingStatus: lastattempt?.gradingstatus,
            submittedAt: submittedAt,
            extensionDueDate: extensionDueDate,
            hasGrade: grade?.grade != nil
        )
    }

    var submission: MoodleAssignmentSubmission {
        let record = attempt
        let plugins = record?.plugins ?? []
        return MoodleAssignmentSubmission(
            status: record?.status,
            modified: record?.timemodified.flatMap(Self.date),
            files: plugins.filter { $0.type == "file" }
                .flatMap { $0.fileareas ?? [] }
                .flatMap { $0.files ?? [] }
                .compactMap(\.model),
            onlineText: Self.text(of: plugins.first { $0.type == "onlinetext" }),
            id: record?.id,
            takesComments: plugins.contains { $0.type == "comments" },
            groupId: lastattempt?.submissiongroup,
            grade: grade,
            extensionDueDate: extensionDueDate
        )
    }

    private var extensionDueDate: Date? { lastattempt?.extensionduedate.flatMap(Self.date) }

    /// Moodle writes "-" for no grade.
    private var grade: MoodleAssignmentGrade? {
        guard let feedback else { return nil }
        let shown = MoodleHTMLText.plainText(fromHTML: feedback.gradefordisplay ?? "")
        let grade = shown.isEmpty || shown == "-" ? nil : shown
        let comments = Self.text(of: feedback.plugins?.first { $0.type == "comments" })
        guard grade != nil || comments != nil else { return nil }
        return MoodleAssignmentGrade(grade: grade, gradedAt: feedback.gradeddate.flatMap(Self.date), feedback: comments)
    }

    private static func text(of plugin: LastAttempt.Plugin?) -> String? {
        guard let text = plugin?.editorfields?.first?.text else { return nil }
        let html = MoodleHTMLText.resolvingPluginFiles(
            in: text, files: (plugin?.fileareas ?? []).flatMap { $0.files ?? [] }.compactMap(\.model)
        )
        return MoodleHTMLText.markdown(fromHTML: html).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : html
    }

    private static func date(_ seconds: Int) -> Date? {
        seconds > 0 ? Date(timeIntervalSince1970: TimeInterval(seconds)) : nil
    }
}

nonisolated private struct CommentPager {
    private struct Pass {
        var byId: [Int: MoodleSubmissionComment] = [:]
        var total = 0
        var totalShrank = false

        mutating func add(_ answer: RawComments) {
            for comment in answer.comments { byId[comment.id] = comment.model }
        }
    }

    let page: (Int) async throws -> RawComments

    func oldestFirst() async throws -> [MoodleSubmissionComment] {
        var pass = try await readEveryPage()
        if pass.totalShrank { pass = try await readEveryPage() }
        if pass.totalShrank { throw MoodleWebserviceError.transientNetwork(underlying: "comments changed while paging") }
        if pass.byId.count < pass.total { pass.add(try await page(0)) }
        return pass.byId.values.sorted { ($0.created, $0.id) < ($1.created, $1.id) }
    }

    private func readEveryPage() async throws -> Pass {
        var pass = Pass()
        for number in 0..<MoodleAssignmentService.commentPageLimit {
            let answer = try await page(number)
            let known = pass.byId.count
            pass.add(answer)
            let count = answer.count ?? 0
            if number > 0, count < pass.total { pass.totalShrank = true }
            pass.total = count
            guard pass.byId.count > known, pass.byId.count < count else { break }
        }
        return pass
    }
}

nonisolated private struct RawComments: Decodable, Sendable {
    struct Comment: Decodable, Sendable {
        let id: Int
        let content: String?
        let timecreated: Int?
        let fullname: String?

        var model: MoodleSubmissionComment {
            MoodleSubmissionComment(
                id: id,
                authorName: fullname ?? "",
                created: Date(timeIntervalSince1970: TimeInterval(timecreated ?? 0)),
                content: content ?? ""
            )
        }
    }

    let comments: [Comment]
    let count: Int?
}

nonisolated private struct RawGroups: Decodable, Sendable {
    struct Group: Decodable, Sendable {
        let id: Int
        let name: String
    }

    let groups: [Group]
}
