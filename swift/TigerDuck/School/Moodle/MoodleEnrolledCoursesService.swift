import Foundation

enum MoodleEnrolledCoursesService {
    static let answerFreshness = FreshnessPolicy(lifetime: 60)
    nonisolated static let usersCoursesFunction = "core_enrol_get_users_courses"

    /// A caller that renews no token neither waits for a request that does, nor hands on its refusal.
    private struct Asker: Hashable {
        let token: String?
        let renewsToken: Bool
    }

    private static let answers = SharedAnswers<Asker, [MoodleEnrolledCourse]>()

    static func fetchEnrolled(for signIn: SignIn, renewsToken: Bool = true) async throws -> [MoodleEnrolledCourse] {
        let token = await MoodleTokenService.shared.currentToken(for: signIn)
        return try await shared(token: token, renewsToken: renewsToken, now: Date()) {
            let tokens = MoodleWebserviceClient.TokenSource.keychain(for: signIn)
            return try await fetchUnshared(for: signIn, tokens: renewsToken ? tokens : tokens.withoutRenewal)
        }
    }

    static func shared(
        token: String?,
        renewsToken: Bool = true,
        now: Date,
        fetch: @escaping () async throws -> [MoodleEnrolledCourse]
    ) async throws -> [MoodleEnrolledCourse] {
        try await answers.answer(for: Asker(token: token, renewsToken: renewsToken), under: answerFreshness, now: now, ask: fetch)
    }

    static func dropSharedAnswer() {
        answers.removeAll()
    }

    private static func fetchUnshared(
        for signIn: SignIn, tokens: MoodleWebserviceClient.TokenSource
    ) async throws -> [MoodleEnrolledCourse] {
        try await MoodleWebserviceClient.withRenewingToken(tokens) { token in
            let userId = try await MoodleSiteInfoService.shared.userId(token: token, for: signIn)
            return try await courses(of: userId, token: token)
        }
    }

    /// For another user, Moodle lists only the courses the account sees them in, past terms too.
    nonisolated static func courses(
        of userId: Int,
        token: String,
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL
    ) async throws -> [MoodleEnrolledCourse] {
        try await MoodleWebserviceClient.call(
            usersCoursesFunction,
            // Moodle otherwise counts every course's participants, which nothing here reads.
            params: [("userid", String(userId)), ("returnusercount", "0")],
            token: token,
            as: [RawMoodleEnrolledCourse].self,
            session: session,
            siteURL: siteURL
        ).map { $0.toMoodleEnrolledCourse() }
    }
}

nonisolated private struct RawMoodleEnrolledCourse: Decodable, Sendable {
    let id: Int
    let fullname: String?
    let shortname: String?
    let idnumber: String?
    let startdate: Int?
    let enddate: Int?

    func toMoodleEnrolledCourse() -> MoodleEnrolledCourse {
        MoodleEnrolledCourse(
            id: id,
            fullname: fullname ?? "",
            shortname: shortname ?? "",
            idnumber: idnumber ?? "",
            startDate: startdate.map { Date(timeIntervalSince1970: TimeInterval($0)) },
            endDate: enddate.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        )
    }
}
