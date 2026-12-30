import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct InboxRefreshTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let news = 501, general = 502, unlisted = 503

    private static func post(_ id: Int, in forumId: Int, at offset: TimeInterval = 0, isRead: Bool = false) -> MoodleNotification {
        MoodleNotification(
            id: id, subject: .discussion(id: id, forumId: forumId), courseId: 7, name: "Post \(id)", date: now + offset, isRead: isRead
        )
    }

    private static func graded(_ id: Int, at offset: TimeInterval = 0) -> MoodleNotification {
        MoodleNotification(
            id: 1000 + id, subject: .graded(assignmentId: id, cmId: 9), courseId: 7, name: "HW \(id)", date: now + offset, isRead: false
        )
    }

    private final class Moodle {
        let root = FileManager.default.temporaryDirectory.appending(path: "InboxRefreshTests-\(UUID().uuidString)")
        lazy var store = InboxStore(folders: CacheFolders(root: root))
        var list: [MoodleNotification] = []
        var forumsFail = false
        private(set) var asked: [String] = []

        deinit { try? FileManager.default.removeItem(at: root) }

        func refresh(at offset: TimeInterval = 0, force: Bool = false, signIn: SignIn = testSignIn, onList: () -> Void = {}) async throws {
            try await InboxRefresh.notifications(for: signIn, force: force, in: store, now: InboxRefreshTests.now + offset) { _ in
                asked.append("list")
                onList()
                return list
            } forums: { courseIds in
                asked.append("forums \(courseIds)")
                if forumsFail { throw URLError(.timedOut) }
                return [(InboxRefreshTests.news, "news"), (InboxRefreshTests.general, "general")].map {
                    MoodleForum(id: $0, courseId: 7, type: $1, name: "", cmid: 1, discussionCount: 1, unreadPostCount: 0)
                }
            } enrolled: {
                asked.append("courses")
                return [MoodleEnrolledCourse(
                    id: 7, fullname: "ZZ0000001 Algebra &amp; Logic", shortname: "", idnumber: "", startDate: nil, endDate: nil
                )]
            }
        }
    }

    @Test("announcements and grades are listed, posts of other forums are not, and a known forum is not asked about again")
    func listsAnnouncementsAndGrades() async throws {
        let moodle = Moodle()
        moodle.list = [Self.post(1, in: Self.news), Self.post(2, in: Self.general), Self.graded(3, at: -10)]
        try await moodle.refresh()

        #expect(moodle.store.items.map(\.content) == [.announcement(discussionId: 1), .graded(assignmentId: 3, cmId: 9)])
        #expect(moodle.store.items.first?.course?.moodleId == 7)
        #expect(moodle.store.items.first?.course?.name.contains("Algebra & Logic") == true)
        #expect(moodle.asked == ["list", "forums [7]", "courses"])

        try await moodle.refresh(force: true)
        #expect(moodle.asked.dropFirst(3) == ["list"])
    }

    @Test("the first list comes read, and a later notification unread unless it was read on Moodle")
    func unreadAfterTheFirstList() async throws {
        let moodle = Moodle()
        moodle.list = [Self.post(1, in: Self.news)]
        try await moodle.refresh()
        #expect(!moodle.store.hasUnread)

        moodle.list = [Self.post(5, in: Self.news, at: 320, isRead: true), Self.post(4, in: Self.news, at: 310)] + moodle.list
        try await moodle.refresh(at: 400)
        #expect(moodle.store.items.map(\.title) == ["Post 5", "Post 4", "Post 1"])
        #expect(moodle.store.items.map(\.isRead) == [true, false, true])
    }

    @Test("Moodle is asked again after five minutes, or at once by a pull")
    func waits() async throws {
        let moodle = Moodle()
        try await moodle.refresh()
        try await moodle.refresh(at: 299)
        #expect(moodle.asked == ["list"])
        try await moodle.refresh(at: 299, force: true)
        try await moodle.refresh(at: 599)
        #expect(moodle.asked == ["list", "list", "list"])
    }

    @Test("a round that fails part way leaves the next one to start over")
    func failure() async throws {
        let moodle = Moodle()
        moodle.list = [Self.post(1, in: Self.news), Self.graded(3)]
        moodle.forumsFail = true
        await #expect(throws: URLError.self) { try await moodle.refresh() }
        #expect(moodle.store.document == InboxDocument())

        moodle.forumsFail = false
        try await moodle.refresh(at: 1)
        #expect(moodle.store.items.count == 2)
        #expect(!moodle.store.hasUnread)
    }

    @Test("a forum missing from Moodle's answer is asked about again with its next post")
    func unlistedForum() async throws {
        let moodle = Moodle()
        moodle.list = [Self.post(1, in: Self.unlisted)]
        try await moodle.refresh()
        moodle.list = [Self.post(2, in: Self.unlisted)] + moodle.list
        try await moodle.refresh(force: true)
        #expect(moodle.asked == ["list", "forums [7]", "list", "forums [7]"])
        #expect(moodle.store.items.isEmpty)
    }

    @Test("grades a day old are asked for every 30 minutes, and by a pull five minutes after the last time and the kept report", arguments: [
        (false, nil, 86_399, false), (false, nil, 86_400, true), (false, 1799, 86_400, false), (false, 1800, 86_400, true),
        (true, nil, 299, false), (true, nil, 300, true), (true, 299, 86_400, false), (true, 300, 86_400, true),
    ] as [(Bool, TimeInterval?, TimeInterval, Bool)])
    func gradesWait(force: Bool, asked: TimeInterval?, kept: TimeInterval, isAsked: Bool) {
        var askedAt = SignInBound<Date?>(empty: nil)
        if let asked { askedAt.set(Self.now - asked, for: testSignIn) }
        #expect(InboxRefresh.takesGradesTurn(
            force: force, now: Self.now, askedAt: &askedAt, keptSince: Self.now - kept, for: testSignIn
        ) == isAsked)
    }

    @Test("a pull just after the page asked for the grades, or after another pull, does not ask again", arguments: [false, true])
    func gradesAskedOnce(force: Bool) {
        var askedAt = SignInBound<Date?>(empty: nil)
        let turns = [(force, 0), (true, 299), (true, 300), (true, 599)].map { force, seconds in
            InboxRefresh.takesGradesTurn(
                force: force, now: Self.now + TimeInterval(seconds), askedAt: &askedAt, keptSince: nil, for: testSignIn
            )
        }
        #expect(turns == [true, false, true, false])
    }

    @Test("a page that shows the kept grades without asking leaves the next pull its turn")
    func keptGradesTakeNoTurn() {
        var askedAt = SignInBound<Date?>(empty: nil)
        let turns = [false, true].map {
            InboxRefresh.takesGradesTurn(
                force: $0, now: Self.now, askedAt: &askedAt, keptSince: Self.now - 3600, for: testSignIn
            )
        }
        #expect(turns == [false, true])
    }

    @Test("a list that arrives after the account signed out is dropped")
    func signedOut() async throws {
        let signIns = SignInSeries()
        let moodle = Moodle()
        moodle.list = [Self.graded(3)]
        try await moodle.refresh(signIn: signIns.currentSignIn) { signIns.end() }
        #expect(moodle.store.document == InboxDocument())
    }
}
