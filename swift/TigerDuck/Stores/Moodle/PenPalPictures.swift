import CoreGraphics
import Foundation

/// The pictures students uploaded to Moodle, for the pen pal pages.
@MainActor
@Observable
final class PenPalPictures {
    private var connected = SignInBound<MoodleMemberPictures?>(empty: nil)
    /// Moodle user IDs by student ID, from the member lists of the student's courses on this device.
    private var coursemates = SignInBound<[String: Int]>(empty: [:])

    private var pictures: MoodleMemberPictures? { connected.value }

    func connect(_ authService: AuthService, for signIn: SignIn) async {
        guard pictures == nil, !signIn.isDemo, let context = MoodleCacheContext.signedIn(authService, for: signIn) else { return }
        await connect(api: .serving(signIn), context: context)
    }

    func connect(api: MoodleCourseAPI, context: MoodleCacheContext) async {
        connected.set(MoodleMemberPictures(api: api, context: context), for: context.signIn)
        var found: [String: Int] = [:]
        for courseId in context.cache.loadEnrolledMoodleCourseIds() {
            let list = context.cache.loadMoodleData(
                MoodleMemberList.self, name: MoodleMemberList.cacheName(courseId: courseId), account: context.account
            )
            for member in list?.value.members ?? [] {
                if let studentId = member.studentId { found[studentId] = member.id }
            }
            await Task.yield()
        }
        coursemates.set(found, for: context.signIn)
    }

    /// Whose picture to ask Moodle for: the user the backend knows, or else the course member of
    /// that student ID. Nil until connected.
    func userId(_ known: Int?, studentId: String) -> Int? {
        pictures == nil ? nil : known ?? coursemates.value[studentId]
    }

    func picture(of moodleUserId: Int?) -> CGImage? {
        moodleUserId.flatMap { pictures?.pictures[MoodleCourseMembersService.publicPicture(of: $0)] }
    }

    func load(_ moodleUserId: Int?, studentId: String) async {
        guard let moodleUserId, let pictures else { return }
        await pictures.loadPicture(of: member(moodleUserId, studentId: studentId, name: studentId))
    }

    func preview(of moodleUserId: Int?, studentId: String, name: String) async -> URL? {
        guard let moodleUserId, let pictures else { return nil }
        return await pictures.picturePreview(of: member(moodleUserId, studentId: studentId, name: name))
    }

    private func member(_ moodleUserId: Int, studentId: String, name: String) -> MoodleMember {
        MoodleMember(
            id: moodleUserId, fullName: name, idNumber: studentId, email: nil, groups: [], roles: [],
            pictureURL: MoodleCourseMembersService.publicPicture(of: moodleUserId), description: "", interests: [], fields: []
        )
    }
}
