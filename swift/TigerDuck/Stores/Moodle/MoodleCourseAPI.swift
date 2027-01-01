import Foundation
import ImageIO

nonisolated struct MoodleCourseAPI: Sendable {
    var functions: @Sendable () async throws -> Set<String>
    var forums: @Sendable (_ courseIds: [Int]) async throws -> [MoodleForum]
    var discussions: @Sendable (_ forumId: Int, _ page: Int) async throws -> [MoodleDiscussion]
    var posts: @Sendable (_ discussionId: Int) async throws -> [MoodlePost] = { _ in [] }
    var markViewed: @Sendable (_ discussionId: Int, _ signIn: SignIn) async throws -> Void
    var materials: @Sendable (_ courseId: Int, _ shown: MoodleCourseMaterials?) async throws -> MoodleCourseMaterials = { _, _ in
        MoodleCourseMaterials(sections: [])
    }
    var markMaterialViewed: @Sendable (_ material: MoodleMaterial, _ signIn: SignIn) async throws -> Void = { _, _ in }
    var download: @Sendable (_ file: MoodleFile, _ progress: @escaping @Sendable (Double) -> Void) async throws -> URL = { _, _ in
        throw CancellationError()
    }
    var members: @Sendable (_ courseId: Int) async throws -> MoodleMemberList = { _ in
        MoodleMemberList(ownId: nil, members: [])
    }
    var picture: @Sendable (_ url: URL) async throws -> Data = { _ in Data() }
    var inlineImage: @Sendable (_ url: URL, _ maxPixelSize: Int, _ signIn: SignIn) async throws -> CGImage = { _, _, _ in
        throw CancellationError()
    }
    var sharedCourses: @Sendable (_ userId: Int) async throws -> [MoodleEnrolledCourse] = { _ in [] }
    var updatePicture: @Sendable (_ jpeg: Data, _ signIn: SignIn) async throws -> Void = { _, _ in
        throw CancellationError()
    }
    var gradeItems: @Sendable (_ courseId: Int) async throws -> [MoodleGradeItem] = { _ in [] }
    var summary: @Sendable (_ courseId: Int) async throws -> MoodleCourseSummary = { _ in .empty }
    var submission: @Sendable (_ assignId: Int) async throws -> MoodleAssignmentSubmission = { _ in
        throw CancellationError()
    }
    var comments: @Sendable (_ cmid: Int, _ submissionId: Int) async throws -> [MoodleSubmissionComment] = { _, _ in [] }
    var groups: @Sendable (_ courseId: Int) async throws -> [Int: String] = { _ in [:] }
    var submissionFetched: @MainActor @Sendable (
        _ status: MoodleSubmissionStatus, _ askedAt: ContinuousClock.Instant, _ context: MoodleCacheContext
    ) -> Void = { _, _, _ in }

    func grades(of courseId: Int) async throws -> MoodleCourseGrades {
        try await ifAllowed(MoodleGradeService.gradeItemsFunction, else: MoodleCourseGrades(items: [])) {
            MoodleCourseGrades(items: try await gradeItems(courseId))
        }
    }

    func ifAllowed<Answer>(_ function: String, else empty: Answer, _ call: () async throws -> Answer) async throws -> Answer {
        guard try await functions().contains(function) else { return empty }
        return try await call()
    }

    static func live(for signIn: SignIn, renewsToken: Bool = true) -> MoodleCourseAPI {
        let stored = MoodleWebserviceClient.TokenSource.keychain(for: signIn)
        let tokens = renewsToken ? stored : stored.withoutRenewal
        let siteInfo = MoodleSiteInfoService.shared
        return MoodleCourseAPI(
            functions: {
                try await MoodleWebserviceClient.withRenewingToken(tokens) { try await siteInfo.functions(token: $0, for: signIn) }
            },
            forums: { courseIds in
                try await MoodleWebserviceClient.withRenewingToken(tokens) {
                    try await MoodleForumService.forums(courseIds: courseIds, token: $0)
                }
            },
            discussions: { forumId, page in
                try await MoodleWebserviceClient.withRenewingToken(tokens) {
                    try await MoodleForumService.discussions(forumId: forumId, page: page, token: $0)
                }
            },
            posts: { discussionId in
                try await MoodleWebserviceClient.withRenewingToken(tokens) {
                    try await MoodleForumService.posts(discussionId: discussionId, token: $0)
                }
            },
            markViewed: { discussionId, signIn in
                try await markDiscussionViewed(discussionId, for: signIn)
            },
            materials: { courseId, shown in
                try await materials(courseId: courseId, shown: shown, for: signIn, tokens: tokens)
            },
            markMaterialViewed: { material, signIn in
                try await logMaterialView(material, for: signIn)
            },
            download: { file, progress in
                try await MoodleTraffic.shared.track {
                    try await MoodleFileRequests.download(file, for: signIn, progress: progress)
                }
            },
            members: { courseId in
                try await MoodleWebserviceClient.withRenewingToken(tokens) { token in
                    MoodleMemberList(
                        ownId: try await siteInfo.userId(token: token, for: signIn),
                        members: try await MoodleCourseMembersService.members(courseId: courseId, token: token)
                    )
                }
            },
            picture: { url in
                try await MoodleFileRequests.picture(url, for: signIn)
            },
            inlineImage: { url, maxPixelSize, signIn in
                try await MoodleFileRequests.inlineImage(url, maxPixelSize: maxPixelSize, for: signIn)
            },
            sharedCourses: { userId in
                try await MoodleWebserviceClient.withRenewingToken(tokens) {
                    try await MoodleEnrolledCoursesService.courses(of: userId, token: $0)
                }
            },
            updatePicture: { jpeg, signIn in
                try await updatePicture(jpeg, for: signIn)
            },
            gradeItems: { courseId in
                try await MoodleWebserviceClient.withRenewingToken(tokens) { token in
                    let userId = try await siteInfo.userId(token: token, for: signIn)
                    return try await MoodleGradeService.gradeItems(courseId: courseId, userId: userId, token: token)
                }
            },
            summary: { courseId in
                try await MoodleWebserviceClient.withRenewingToken(tokens) {
                    try await MoodleCourseSummaryService.summary(courseId: courseId, token: $0)
                }
            },
            submission: { assignId in
                try await MoodleAssignmentService.submission(assignId: assignId, for: signIn)
            },
            comments: { cmid, submissionId in
                try await MoodleWebserviceClient.withRenewingToken(tokens) {
                    try await MoodleAssignmentService.comments(cmid: cmid, submissionId: submissionId, token: $0)
                }
            },
            groups: { courseId in
                try await MoodleWebserviceClient.withRenewingToken(tokens) { token in
                    let userId = try await siteInfo.userId(token: token, for: signIn)
                    return try await MoodleAssignmentService.groups(courseId: courseId, userId: userId, token: token)
                }
            },
            submissionFetched: recordSubmission
        )
    }

    @MainActor
    static func recordSubmission(
        _ status: MoodleSubmissionStatus, askedAt: ContinuousClock.Instant, in context: MoodleCacheContext
    ) {
        Task {
            await AssignmentFetch.takeSubmissionStatus(
                status, askedAt: askedAt, assignments: context.assignments, for: context.signIn
            )
        }
    }

    static func markDiscussionViewed(
        _ discussionId: Int,
        for signIn: SignIn,
        tokens: MoodleWebserviceClient.TokenSource? = nil,
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL
    ) async throws {
        try await MoodleWebserviceClient.withRenewingToken((tokens ?? .keychain(for: signIn)).bound(to: signIn)) { token in
            guard signIn.isCurrent, !Task.isCancelled else { throw CancellationError() }
            try await MoodleForumService.markViewed(
                discussionId: discussionId, token: token, session: session, siteURL: siteURL
            )
        }
    }

    static func updatePicture(
        _ jpeg: Data,
        for signIn: SignIn,
        tokens: MoodleWebserviceClient.TokenSource? = nil,
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL
    ) async throws {
        try await MoodleWebserviceClient.withRenewingToken((tokens ?? .keychain(for: signIn)).bound(to: signIn)) { token in
            try await MoodleProfilePictureService.update(
                jpeg: jpeg, token: token, for: signIn, session: session, siteURL: siteURL
            )
        }
    }

    /// Moodle can change the private access key while the token stays, so a list that differs from
    /// `shown` is also checked with the key of a lookup sent once it had arrived.
    static func materials(
        courseId: Int,
        shown: MoodleCourseMaterials?,
        for signIn: SignIn,
        tokens: MoodleWebserviceClient.TokenSource? = nil,
        siteInfo: MoodleSiteInfoService = .shared,
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL
    ) async throws -> MoodleCourseMaterials {
        try await MoodleWebserviceClient.withRenewingToken((tokens ?? .keychain(for: signIn)).bound(to: signIn)) { token in
            let known = try await siteInfo.siteInfo(token: token, for: signIn)
            let contents = try await MoodleCourseContentsService.contents(
                courseId: courseId, token: token, session: session, siteURL: siteURL
            )
            let arrived = ContinuousClock.now
            func checked(with infos: [MoodleSiteInfoService.SiteInfo]) -> MoodleCourseMaterials {
                var materials = contents.checked(against: [token] + infos.flatMap(\.keys))
                materials.staysInMemory = infos.contains { $0.unusableKey != nil }
                return materials
            }
            let unchanged = checked(with: [known])
            guard unchanged != shown else { return unchanged }
            return checked(with: [known, try await siteInfo.siteInfo(token: token, for: signIn, sentAfter: arrived)])
        }
    }

    static func logMaterialView(
        _ material: MoodleMaterial,
        for signIn: SignIn,
        tokens: MoodleWebserviceClient.TokenSource? = nil,
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL
    ) async throws {
        try await MoodleWebserviceClient.withRenewingToken((tokens ?? .keychain(for: signIn)).bound(to: signIn)) { token in
            guard signIn.isCurrent, !Task.isCancelled else { throw CancellationError() }
            try await MoodleCourseContentsService.markViewed(material, token: token, session: session, siteURL: siteURL)
        }
    }
}
