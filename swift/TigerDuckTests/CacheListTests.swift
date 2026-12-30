import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct CacheListTests {
    private static let day: TimeInterval = 24 * 60 * 60
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)

    @MainActor
    private final class Bench {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CacheListTests-\(UUID().uuidString)", isDirectory: true)
        lazy var cache = TestCache(
            cacheDir: root.appendingPathComponent("cache", isDirectory: true),
            persistentDir: root.appendingPathComponent("persistent", isDirectory: true)
        )
        let signedIn = TestSignIn()
        var now = CacheListTests.start
        var tick: TimeInterval = 0
        var stored: [String: Date] = [:]
        var loaded: [String] = []
        var failures: [String: any Error] = [:]
        var isAllowed = true
        var savesData = false
        var onLoad: () -> Void = {}

        lazy var context = MoodleCacheContext(account: "B11399001", cache: cache.moodle, signIn: signedIn.signIn) { [unowned self] in
            now += tick
            return now
        }

        deinit { try? FileManager.default.removeItem(at: root) }

        func entry(_ name: String, _ ids: [Int], days: Double? = 7, version: Int = 1) -> CacheListEntry {
            CacheListEntry(name: name, version: version, lifetime: days.map { $0 * CacheListTests.day }, copies: ids.map { id in
                let key = "\(name)/\(id)"
                return CacheListEntry.Copy(
                    id: id,
                    fetchedAt: { [unowned self] in stored[key] },
                    load: { [unowned self] in
                        loaded.append(key)
                        onLoad()
                        if let failure = failures[key] { throw failure }
                        stored[key] = now
                    }
                )
            })
        }

        func run(_ entries: CacheListEntry...) async {
            let list = CacheList(conditions: .init(
                isAllowed: { [unowned self] _ in isAllowed }, savesData: { [unowned self] in savesData }, waitForIdle: {}
            ))
            await list.run(entries, in: context)
        }
    }

    @Test("missing and old copies load in the list's order, and a fresh one does not")
    func loadsWhatIsMissing() async {
        let bench = Bench()
        bench.stored = ["a/2": Self.start - 6 * Self.day, "a/3": Self.start - 7 * Self.day, "once/9": Self.start - 900 * Self.day]
        await bench.run(bench.entry("a", [1, 2, 3]), bench.entry("once", [8, 9], days: nil))
        #expect(bench.loaded == ["a/1", "a/3", "once/8"])
    }

    @Test("a day takes at most 20 copies, and the next goes on from there")
    func dailyLimit() async {
        let bench = Bench()
        let entry = bench.entry("a", Array(1...25))
        await bench.run(entry)
        await bench.run(entry)
        #expect(bench.loaded.count == CacheList.dailyLimit)

        bench.now += Self.day
        await bench.run(entry)
        #expect(bench.loaded == (1...25).map { "a/\($0)" })
    }

    @Test("a copy Moodle refuses waits a day while the others load")
    func refusedCopy() async {
        let bench = Bench()
        bench.failures = ["a/1": MoodleWebserviceError.accessDenied]
        let entry = bench.entry("a", [1, 2])
        await bench.run(entry)
        await bench.run(entry)
        #expect(bench.loaded == ["a/1", "a/2"])

        bench.now += Self.day
        await bench.run(entry)
        #expect(bench.loaded == ["a/1", "a/2", "a/1"])
    }

    @Test("a copy Moodle fails on ends the round and waits a day, so the next round goes on with the others", arguments: [
        .transientNetwork(underlying: "slow", code: .timedOut), .transientNetwork(underlying: "dropped", code: .networkConnectionLost),
        .httpStatus(code: 500), .malformedResponse(detail: "a page"), .siteMaintenance, .invalidToken,
    ] as [MoodleWebserviceError])
    func failingCopy(error: MoodleWebserviceError) async {
        let bench = Bench()
        bench.failures = ["a/1": error]
        let entry = bench.entry("a", [1, 2])
        await bench.run(entry)
        #expect(bench.loaded == ["a/1"])
        await bench.run(entry)
        #expect(bench.loaded == ["a/1", "a/2"])
    }

    @Test("a load the app's leaving interrupts counts as tried")
    func interruptedLoad() async {
        let bench = Bench()
        let entry = bench.entry("a", [1, 2])
        let round = Task { await bench.run(entry) }
        bench.onLoad = { round.cancel() }
        bench.failures = ["a/1": MoodleWebserviceError.accessDenied]
        await round.value
        #expect(bench.loaded == ["a/1"])

        bench.onLoad = {}
        await bench.run(entry)
        #expect(bench.loaded == ["a/1", "a/2"])
    }

    @Test("a round that starts while the last load of an ended one still runs does not ask for that copy again")
    func overlappingRounds() async throws {
        let bench = Bench()
        let entry = bench.entry("a", [1, 2])
        bench.failures = ["a/1": MoodleWebserviceError.accessDenied]
        let answer = ManualSleeper()
        let slow = CacheListEntry(name: "a", lifetime: 7 * Self.day, copies: [
            CacheListEntry.Copy(id: 1, fetchedAt: { nil }, load: {
                await answer.sleep(for: .zero)
                throw MoodleWebserviceError.accessDenied
            }),
        ])
        let idle = ManualSleeper()
        let first = CacheList(conditions: .init(isAllowed: { _ in true }, savesData: { false }, waitForIdle: {}))
        let second = CacheList(conditions: .init(
            isAllowed: { _ in true }, savesData: { false }, waitForIdle: { await idle.sleep(for: .zero) }
        ))
        let ended = Task { await first.run([slow], in: bench.context) }
        try await answer.waitUntilArmed()
        let next = Task { await second.run([entry], in: bench.context) }
        try await idle.waitUntilArmed()
        ended.cancel()
        await answer.fire()
        await ended.value

        await idle.fire()
        try await idle.waitUntilArmed(atLeast: 2)
        await idle.fire()
        await next.value
        #expect(bench.loaded == ["a/2"])
    }

    @Test("an announcement read on the page while the list loads the forums stays read")
    func readMeanwhile() async throws {
        let bench = Bench()
        bench.cache.moodle.replaceMoodleCourseIdMap(["1151CS1001301": 11], enrolled: [11], for: bench.signedIn.signIn)
        let answer = ManualSleeper()
        let forum = MoodleForum(id: 1, courseId: 11, type: "news", name: "", cmid: 1, discussionCount: 1, unreadPostCount: 1)
        let api = MoodleCourseAPI(
            functions: { MoodleCourseStore.forumFunctions },
            forums: { _ in await answer.sleep(for: .zero); return [forum] }, discussions: { _, _ in [] }, markViewed: { _, _ in }
        )
        bench.context.save(MoodleTermForums(courseIds: [11], forums: [forum]), fetchedAt: bench.now - 8 * Self.day, name: MoodleTermForums.cacheName)
        let page = MoodleCourseStore(courseId: 11, termCourseIds: [11], context: bench.context, api: api)
        let entry = try #require(CacheListEntry.moodle(in: bench.context, api: api, term: "1151").first { $0.name == "forums" })

        let load = Task { try await entry.copies[0].load() }
        try await answer.waitUntilArmed()
        page.forums.applyUserEdit { $0.forums[0].unreadPostCount = 0 }
        await answer.fire()
        try await load.value
        let stored = bench.cache.moodle.loadMoodleData(MoodleTermForums.self, name: MoodleTermForums.cacheName, account: "B11399001")
        #expect(stored?.value.forums.first?.unreadPostCount == 0)
    }

    @Test("no network or a cancelled request ends the round, and the copy is asked for in the next",
          arguments: [URLError.Code.notConnectedToInternet, .cancelled])
    func notAsked(code: URLError.Code) async {
        let bench = Bench()
        bench.failures = ["a/1": MoodleWebserviceError.network(URLError(code))]
        let entry = bench.entry("a", [1, 2])
        await bench.run(entry)
        #expect(bench.loaded == ["a/1"])

        bench.failures = [:]
        await bench.run(entry)
        #expect(bench.loaded == ["a/1", "a/1", "a/2"])
    }

    @Test("the page's answer stays when the list, which asked before it, is answered after it")
    func answeredOutOfOrder() async throws {
        let bench = Bench()
        bench.cache.moodle.replaceMoodleCourseIdMap(["1151CS1001301": 11], enrolled: [11], for: bench.signedIn.signIn)
        let answer = ManualSleeper()
        func api(news count: Int, after wait: @escaping @Sendable () async -> Void = {}) -> MoodleCourseAPI {
            let forum = MoodleForum(id: 1, courseId: 11, type: "news", name: "", cmid: 1, discussionCount: count, unreadPostCount: 0)
            return MoodleCourseAPI(
                functions: { MoodleCourseStore.forumFunctions },
                forums: { _ in await wait(); return [forum] }, discussions: { _, _ in [] }, markViewed: { _, _ in }
            )
        }
        let slow = api(news: 1) { await answer.sleep(for: .zero) }
        let entry = try #require(CacheListEntry.moodle(in: bench.context, api: slow, term: "1151").first { $0.name == "forums" })
        let load = Task { try await entry.copies[0].load() }
        try await answer.waitUntilArmed()
        let page = MoodleCourseStore(courseId: 11, termCourseIds: [11], context: bench.context, api: api(news: 2))
        await page.refreshForums()

        await answer.fire()
        try await load.value

        let stored = bench.cache.moodle.loadMoodleData(MoodleTermForums.self, name: MoodleTermForums.cacheName, account: "B11399001")
        #expect(stored?.value.forums.first?.discussionCount == 2)
    }

    @Test("a count one page reads goes into the forum list another load stored since, and leaves the rest of it")
    func derivedCount() async throws {
        let bench = Bench()
        func forums(_ count: Int) -> MoodleTermForums {
            MoodleTermForums(courseIds: [11], forums: [1, 2].map { id in
                MoodleForum(id: id, courseId: 11, type: "news", name: "", cmid: id, discussionCount: count, unreadPostCount: 0)
            })
        }
        func feed() -> MoodleFeed<MoodleTermForums> {
            MoodleFeed(cacheName: MoodleTermForums.cacheName, ttl: Self.day, context: bench.context)
        }
        let (earlier, later) = (forums(1), forums(5))
        let page = feed()
        await page.refresh { earlier }
        bench.now += 60
        await feed().refresh { later }
        page.applyDerived { $0.forums[0].discussionCount = 6 }

        let stored = bench.cache.moodle.loadMoodleData(MoodleTermForums.self, name: MoodleTermForums.cacheName, account: "B11399001")
        #expect(stored?.value.forums.map(\.discussionCount) == [6, 5])
        #expect(stored?.fetchedAt == bench.now)
        #expect(page.value?.forums.map(\.discussionCount) == [6, 1])
    }

    @Test(
        "reading an announcement counts it off the forum list another load stored since, unless that list has fewer unread already",
        arguments: [(stored: 1, expected: 1), (stored: 2, expected: 1), (stored: 3, expected: 2)]
    )
    func readCount(stored newer: Int, expected: Int) async throws {
        let bench = Bench()
        func forums(unread: Int) -> MoodleTermForums {
            MoodleTermForums(courseIds: [11], forums: [
                MoodleForum(id: 1, courseId: 11, type: "news", name: "", cmid: 1, discussionCount: 5, unreadPostCount: unread),
            ])
        }
        func feed() -> MoodleFeed<MoodleTermForums> {
            MoodleFeed(cacheName: MoodleTermForums.cacheName, ttl: Self.day, context: bench.context)
        }
        let announcement = MoodleDiscussion(
            id: 7, postId: 7, title: "", message: "", preview: "", created: bench.now, modified: bench.now,
            isPinned: false, unreadCount: 1, replyCount: 0, authorName: nil, attachments: []
        )
        let list = MoodleFeed<MoodleDiscussionList>(cacheName: "discussions", ttl: Self.day, context: bench.context)
        await list.refresh { MoodleDiscussionList(forumId: 1, discussions: [announcement], pageCount: 1, hasMore: true) }
        let (shown, later) = (forums(unread: 2), forums(unread: newer))
        let page = feed()
        await page.refresh { shown }
        await feed().refresh { later }

        let api = MoodleCourseAPI(functions: { [] }, forums: { _ in [] }, discussions: { _, _ in [] }, markViewed: { _, _ in })
        MoodleDiscussionPages(forumId: 1, feed: list, date: \.created, forums: page, api: api).markRead(7)

        let stored = bench.cache.moodle.loadMoodleData(MoodleTermForums.self, name: MoodleTermForums.cacheName, account: "B11399001")
        #expect(stored?.value.forums.first?.unreadPostCount == expected)
        #expect(page.value?.forums.first?.unreadPostCount == 1)
    }

    @Test("leaving the app ends the request in flight, and the next round asks for it again")
    func leavingEndsTheRequest() async throws {
        let bench = Bench()
        bench.cache.moodle.replaceMoodleCourseIdMap(["1151CS1001301": 11], enrolled: [11], for: bench.signedIn.signIn)
        let api = MoodleCourseAPI(
            functions: { MoodleCourseStore.forumFunctions },
            forums: { _ in
                await MainActor.run { bench.loaded.append("asked") }
                try await Task.sleep(for: .seconds(5))
                return []
            }, discussions: { _, _ in [] }, markViewed: { _, _ in }
        )
        let entry = try #require(CacheListEntry.moodle(in: bench.context, api: api, term: "1151").first { $0.name == "forums" })
        let round = Task { await bench.run(entry) }
        try await waitUntil { bench.loaded == ["asked"] }
        round.cancel()
        await round.value

        #expect(entry.copies[0].fetchedAt() == nil)
        let log = bench.cache.moodle.loadMoodleData(CacheListLog.self, name: CacheListLog.cacheName, account: "B11399001")?.value
        #expect((log ?? CacheListLog()).triesInLastDay(now: bench.now) == 0)
    }

    @Test("a course with a downloaded file keeps its materials, and another term's forums stay while they are fresh")
    func leavesWhatTheStudentKept() async throws {
        let bench = Bench()
        bench.cache.moodle.replaceMoodleCourseIdMap(
            ["1151CS1001301": 11, "1151CS1002301": 12], enrolled: [11, 12], for: bench.signedIn.signIn
        )
        let downloads = MoodleFileDownloads(root: bench.root.appendingPathComponent("files", isDirectory: true))
        let file = MoodleFile(name: "week 1.pdf", size: 1, url: "https://example.com/1.pdf", mimeType: nil, modified: nil)
        let copy = downloads.location(of: file, owner: .module(1), courseId: 11, account: "B11399001")
        try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
        let entries = CacheListEntry.moodle(in: bench.context, downloads: downloads, term: "1151")
        try Data([1]).write(to: copy)
        bench.tick = 1
        for name in ["materials", "grades"] {
            let entry = try #require(entries.first { $0.name == name })
            await bench.run(CacheListEntry(name: name, lifetime: entry.lifetime, copies: entry.copies.map { copy in
                CacheListEntry.Copy(id: copy.id, fetchedAt: copy.fetchedAt, isKept: copy.isKept) {
                    bench.loaded.append("\(name)/\(copy.id)")
                }
            }))
        }
        #expect(bench.loaded == ["materials/12", "grades/11", "grades/12"])

        bench.context.save(MoodleTermForums(courseIds: [5], forums: []), fetchedAt: bench.now, name: MoodleTermForums.cacheName)
        #expect(entries.first { $0.name == "forums" }?.copies.first?.fetchedAt() == bench.now)
    }

    @Test("nothing loads while the rollout is off or the phone saves data")
    func conditions() async {
        let bench = Bench()
        let entry = bench.entry("a", [1, 2])
        bench.isAllowed = false
        await bench.run(entry)
        #expect(bench.loaded.isEmpty)

        bench.isAllowed = true
        bench.onLoad = { [unowned bench] in bench.savesData = true }
        await bench.run(entry)
        #expect(bench.loaded == ["a/1"])
    }

    @Test("a sign-out ends the round and leaves nothing behind")
    func signOut() async {
        let bench = Bench()
        bench.onLoad = { [unowned bench] in bench.signedIn.signOut() }
        await bench.run(bench.entry("a", [1, 2]))
        #expect(bench.loaded == ["a/1"])
        #expect(bench.cache.moodle.loadMoodleData(CacheListLog.self, name: CacheListLog.cacheName, account: "B11399001") == nil)
    }

    @Test("a raised version loads the copies stored before it again, once")
    func raisedVersion() async {
        let bench = Bench()
        bench.tick = 1
        await bench.run(bench.entry("a", [1], days: nil))
        bench.now += 60
        for _ in 1...2 { await bench.run(bench.entry("a", [1], days: nil, version: 2)) }
        bench.now += 30 * Self.day
        await bench.run(bench.entry("a", [1], days: nil, version: 2))
        #expect(bench.loaded == ["a/1", "a/1"])
    }

    @Test("a log with fields missing or unknown is read, and keeps the entries this version does not know")
    func logOfAnotherVersion() throws {
        let json = #"{"triedAt": {"later/1": 800000000}, "added": true}"#
        let log = try JSONDecoder().decode(CacheListLog.self, from: Data(json.utf8))
        let now = Date(timeIntervalSinceReferenceDate: 800_000_060)
        #expect(log.triesInLastDay(now: now) == 1)
        #expect(!log.isDue(1, of: "later", fetchedAt: nil, lifetime: nil, now: now))
        #expect(try JSONDecoder().decode(CacheListLog.self, from: Data("{}".utf8)) == CacheListLog())
    }

    @Test("the Moodle entries store each copy where the course's page reads it")
    func moodleEntries() async throws {
        let bench = Bench()
        bench.cache.moodle.replaceMoodleCourseIdMap(
            ["1151CS1001301": 11, "1151CS1002301": 12, "1142CS0001301": 5, "1151CS1003301": 99], enrolled: [11, 12, 5],
            for: bench.signedIn.signIn
        )
        var api = MoodleCourseAPI(
            functions: { MoodleCourseStore.forumFunctions.union([
                MoodleCourseMembersService.membersFunction, MoodleCourseContentsService.contentsFunction,
                MoodleGradeService.gradeItemsFunction, MoodleCourseSummaryService.coursesFunction,
            ]) },
            forums: { _ in [] }, discussions: { _, _ in [] }, markViewed: { _, _ in }
        )
        api.members = { courseId in
            MoodleMemberList(ownId: courseId, members: [])
        }
        let entries = CacheListEntry.moodle(in: bench.context, api: api, term: "1151")
        #expect(entries.map { "\($0.name): \($0.copies.map(\.id))" } == [
            "members: [11, 12]", "forums: [11]", "materials: [11, 12]", "grades: [11, 12]", "summary: [11, 12]", "past_members: [5]",
        ])
        for copy in entries.flatMap(\.copies) {
            #expect(copy.fetchedAt() == nil)
            try await copy.load()
            #expect(copy.fetchedAt() == bench.now)
        }

        let page = MoodleCourseStore(courseId: 12, termCourseIds: [11, 12], context: bench.context, api: api)
        #expect(page.members.value?.ownId == 12)
        #expect(page.forumsFetchedAt == bench.now)
        #expect([page.materials.fetchedAt, page.grades.fetchedAt, page.summary.fetchedAt] == Array(repeating: bench.now, count: 3))
    }

    @Test("work that waits its turn goes on only after Moodle has been left alone long enough")
    func waitsForIdle() async throws {
        let traffic = MoodleTraffic()
        let answer = ManualSleeper()
        let request = Task { await traffic.track { await answer.sleep(for: .zero) } }
        try await answer.waitUntilArmed()
        let pause = ManualSleeper()
        let waiting = Task { await traffic.waitUntilIdle(for: .seconds(3600)) { await pause.sleep(for: $0) } }
        try await pause.waitUntilArmed()
        #expect(await pause.requestedDurations == [.seconds(3600)])

        await answer.fire()
        await request.value
        await pause.fire()
        try await pause.waitUntilArmed(atLeast: 2)
        #expect(try #require(await pause.requestedDurations.last) < .seconds(3600))
        waiting.cancel()
        await waiting.value

        await traffic.waitUntilIdle(for: .zero) { _ in Issue.record("waited although Moodle was idle") }
    }
}
