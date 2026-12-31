import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct InboxRefreshTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let algebra = InboxItem.Course(moodleId: 7, courseNo: "ZZ0000001", name: "Algebra")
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

    @Test("grades a day old are asked for every 30 minutes, every 6 hours in the background, and by a pull five minutes after the last time and the kept report", arguments: [
        (.inApp, nil, 86_399, false), (.inApp, nil, 86_400, true), (.inApp, 1799, 86_400, false), (.inApp, 1800, 86_400, true),
        (.background, nil, 86_399, false), (.background, 21_599, 86_400, false), (.background, 21_600, 86_400, true),
        (.pull, nil, 299, false), (.pull, nil, 300, true), (.pull, 299, 86_400, false), (.pull, 300, 86_400, true),
    ] as [(InboxRefresh.GradesCheck, TimeInterval?, TimeInterval, Bool)])
    func gradesWait(check: InboxRefresh.GradesCheck, asked: TimeInterval?, kept: TimeInterval, isAsked: Bool) {
        let store = Moodle().store
        if let asked { store.update(for: testSignIn) { $0.gradesAskedAt = Self.now - asked } }
        #expect(InboxRefresh.takesGradesTurn(check, now: Self.now, in: store, keptSince: Self.now - kept, for: testSignIn) == isAsked)
    }

    @Test("a pull just after the page asked for the grades, or after another pull, does not ask again", arguments: [InboxRefresh.GradesCheck.inApp, .pull])
    func gradesAskedOnce(first: InboxRefresh.GradesCheck) {
        let store = Moodle().store
        let turns = [(first, 0), (.pull, 299), (.pull, 300), (.pull, 599)].map { check, seconds in
            InboxRefresh.takesGradesTurn(
                check, now: Self.now + TimeInterval(seconds), in: store, keptSince: nil, for: testSignIn
            )
        }
        #expect(turns == [true, false, true, false])
    }

    @Test("a page that shows the kept grades without asking leaves the next pull its turn")
    func keptGradesTakeNoTurn() {
        let store = Moodle().store
        let turns = [InboxRefresh.GradesCheck.inApp, .pull].map {
            InboxRefresh.takesGradesTurn($0, now: Self.now, in: store, keptSince: Self.now - 3600, for: testSignIn)
        }
        #expect(turns == [false, true])
    }

    @Test("the closed app asks for the kept courses' assignments, once a round of the open app read the first ones")
    func assignmentsInBackground() async throws {
        let store = Moodle().store
        var asked: [[Int]] = []
        let check = {
            try await InboxRefresh.assignments(for: testSignIn, in: store, now: Self.now) { courseIds in
                asked.append(courseIds)
                return [MoodleAssignmentRecord(
                    assignId: 1, cmId: 9001, courseId: 7, name: "HW 1", dueDate: nil, cutoffDate: nil,
                    allowSubmissionsFromDate: nil, intro: "", noSubmissions: false, modified: Self.now
                )]
            }
        }
        store.update(for: testSignIn) {
            $0.courses = [8: InboxItem.Course(moodleId: 8, courseNo: "ZZ0000002", name: "Physics"), 7: Self.algebra]
        }
        try await check()
        #expect(asked.isEmpty)
        store.note([], records: [], now: Self.now - 3600, for: testSignIn)
        try await check()
        #expect(asked == [[7, 8]])
        #expect(store.items.map(\.title) == ["HW 1"])
        #expect(store.hasUnread)
    }

    @Test("a notification of a course the list already knows asks for no courses")
    func knownCourse() async throws {
        let moodle = Moodle()
        moodle.store.update(for: testSignIn) { $0.courses = [7: Self.algebra] }
        moodle.list = [Self.graded(3)]
        try await moodle.refresh()
        #expect(moodle.asked == ["list"])
        #expect(moodle.store.items.first?.course == Self.algebra)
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
