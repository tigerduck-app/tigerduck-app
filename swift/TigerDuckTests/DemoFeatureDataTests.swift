import Defaults
import Foundation
import Testing
import TigerDuckCore
@testable import TigerDuck

private nonisolated final class DemoSeriesRefusal: DemoRequestRefusal {
    static let series = SignInSeries()

    override class var signIns: SignInSeries { series }
}

@Suite("Demo account features", .serialized)
@MainActor
struct DemoFeatureDataTests {
    private static func day(_ text: String) throws -> Date { try #require(DemoTime.date(text)) }

    private static func activities(of fixture: DemoFixture) -> [DemoFixture.Club.Activity] {
        (fixture.clubs ?? []).flatMap { $0.activities ?? [] }
    }

    private static func writtenChanges(today: Date) throws -> (changes: CourseChanges, courses: [SDCourse]) {
        let folder = DemoAccountTests.Folder()
        let calls = DemoAccountTests.Calls()
        var account = DemoAccountTests.account(folder, calls: calls)
        account.now = { today }
        account.write(try #require(account.fixture), for: DemoAccountTests.demoSignIn())
        let courses = folder.cache.courses.loadCourses(semester: CourseSelectionService.currentSemesterCode())
        return (try CourseChanges(json: try #require(calls.courseChanges.last)), courses)
    }

    @Test("from a Tuesday, a course change of every kind falls in the coming week, on a class of its course")
    func courseChangesFillTheComingWeek() throws {
        let tuesday = try Self.day("2026-11-24T09:00")
        let (changes, courses) = try Self.writtenChanges(today: tuesday)
        let listed = try #require(DemoFixture.bundled?.courseChanges)
        let week = (0..<7).map { tuesday.addingTimeInterval(Double($0) * 86_400) }

        #expect(changes.hasAnswered)
        #expect(Set(listed.map(\.kind)) == ["cancelled", "room", "start", "end", "note", "assessment", "online"])
        for change in listed {
            let course = try #require(courses.first { $0.courseNo == change.courseNo })
            let shown = week.flatMap { CourseTimeSlot.changedMeetings(of: course, on: $0, changes: changes) }.flatMap(\.changes)
            let row = try #require(shown.first { $0.id == change.id }, "change \(change.id) is on no class")
            #expect(row.kind.rawValue == change.kind)
            #expect((row.noteZh, row.noteEn) == (change.note?.text(in: .zh), change.note?.text(in: .en)))
        }
    }

    @Test("from a Thursday, the changes of Thursday are today's and Wednesday's are next week's")
    func courseChangesRollWithTheWeek() throws {
        let (changes, _) = try Self.writtenChanges(today: try Self.day("2026-11-26T20:00"))

        #expect(changes.days(courseNo: "BA3208301") == [try Self.day("2026-12-02")])
        #expect(changes.days(courseNo: "BA4407701") == [try Self.day("2026-11-26")])
    }

    @Test("the demo's transcript fills the score cache with this term and the four regular ones before it")
    func transcriptFillsTheScoreCache() throws {
        let folder = DemoAccountTests.Folder()
        let account = DemoAccountTests.account(folder)
        let fixture = try #require(account.fixture)
        let scores = try #require(fixture.scores)
        let current = CourseSelectionService.currentSemesterCode()
        let earlier = (1...4).reduce(into: [try #require(AcademicTerm(code: current))]) { terms, _ in
            terms.append(terms[terms.count - 1].previousRegular)
        }.dropFirst().map(\.code).reversed()

        account.write(fixture, for: DemoAccountTests.demoSignIn())
        let files = ScoreReportFiles(folders: folder.cache.folders)
        let report = try #require(files.loadScoreReport(studentId: DemoAccountTests.studentId)).report

        #expect(report.student == scores.student?.text(in: .en))
        #expect(report.currentTerm == current)
        #expect(report.rankings.map(\.term) == Array(earlier))
        #expect(Set(report.courses.map(\.term)) == Set(earlier + [current]))
        #expect(report.courses.count == (scores.terms ?? []).flatMap { $0.courses ?? [] }.count)
        #expect((report.creditSummary.earned.total, report.creditSummary.enrolled.total) == (74, 20))
        #expect((report.currentCredits.earned.total, report.currentCredits.enrolled.total) == (74, 20))
        #expect(report.creditSummary.earned.distance == 2)
        let trend = GPATrendPoint.trend(for: report)
        #expect(trend.map(\.term) == earlier + [current])
        for ranking in report.rankings {
            let semester = try #require(NTUSTGradePoints.gpa(of: report.courses.filter { $0.term == ranking.term }))
            let soFar = report.courses.filter { !AcademicTerm.precedes(ranking.term, $0.term) }
            let cumulative = try #require(NTUSTGradePoints.gpa(of: soFar))
            #expect(abs(try #require(ranking.semester.gpa) - semester) < 0.006, "\(ranking.term)'s GPA is not its grades'")
            #expect(abs(try #require(ranking.cumulative.gpa) - cumulative) < 0.006, "\(ranking.term)'s cumulative GPA is not its grades'")
        }

        let shown = ScoreViewModel(
            reports: ScoreReports(stored: { NTUSTScoreService.cachedScoreReport(studentId: $0, files: files) })
        )
        shown.showCachedReport(for: DemoAccountTests.studentId)
        #expect(shown.hasContent)
        #expect(shown.groupedCourses.map(\.term) == [current] + earlier.reversed())
    }

    @Test("only a past course passed, exempted or graded above failing earns its credits")
    func creditsEarned() throws {
        let json = Data("""
        {"terms": [
            {"termsAgo": 1, "courses": [
                {"code": "BA0000001", "name": "graded", "credits": 1, "grade": "C-"},
                {"code": "BA0000002", "name": "passed", "credits": 2, "grade": "通過", "status": "passed"},
                {"code": "BA0000003", "name": "exempted", "credits": 4, "grade": "抵免", "status": "exempted"},
                {"code": "BA0000004", "name": "failed", "credits": 8, "grade": "D"},
                {"code": "BA0000005", "name": "withdrawn", "credits": 16, "grade": "二次退選", "status": "withdrew"},
                {"code": "BA0000006", "name": "pending", "credits": 32, "grade": "成績未到", "status": "pending"},
                {"code": "BA0000007", "name": "not counted", "credits": 64, "grade": "A", "creditType": "not_counted"}
            ]},
            {"termsAgo": 0, "courses": [{"code": "BA0000008", "name": "this term", "credits": 128, "grade": "A"}]}
        ]}
        """.utf8)
        let scores = try JSONDecoder().decode(DemoFixture.Scores.self, from: json)

        let report = try #require(scores.report(in: .en, currentTerm: "1151", enrolledCredits: 128))

        #expect((report.creditSummary.earned.total, report.creditSummary.enrolled.total) == (7, 128))
    }

    @Test("a transcript written for a demo sign-in that has ended is not kept")
    func aTranscriptOfAnEndedSignInIsNotKept() throws {
        let folder = DemoAccountTests.Folder()
        let account = DemoAccountTests.account(folder)
        let signIns = SignInSeries()
        signIns.startDemo()
        let ended = signIns.currentSignIn
        signIns.end()

        account.write(try #require(account.fixture), for: ended)

        #expect(ScoreReportFiles(folders: folder.cache.folders).loadScoreReport(studentId: DemoAccountTests.studentId) == nil)
    }

    @Test("from a Tuesday, Wednesday's club activity is this week's and Monday's is next week's")
    func clubsFillTheComingWeek() throws {
        let calls = DemoAccountTests.Calls()
        var account = DemoAccountTests.account(DemoAccountTests.Folder(), calls: calls)
        let tuesday = try Self.day("2026-11-24T09:00")
        account.now = { tuesday }
        let fixture = try #require(account.fixture)
        let subscribed = (fixture.clubs ?? []).filter { $0.subscribed == true }.map(\.id)

        account.write(fixture, for: DemoAccountTests.demoSignIn())
        let names = Dictionary(uniqueKeysWithValues: calls.clubs.map { ($0.id, $0.displayName(chinese: false)) })
        let shown = ClubActivities.occurrences(
            of: calls.clubActivities, on: ["2026-11-24", "2026-11-25", "2026-11-30"],
            clubs: subscribed.map { (id: $0, color: UInt32(0)) }, names: names
        )

        let days = Dictionary(uniqueKeysWithValues: shown.map { ($0.id, $0.day) })
        #expect((days[991001], days[991002]) == ("2026-11-25", "2026-11-30"))
        #expect(Set(shown.map(\.clubID)) == Set(subscribed))
        #expect(shown.allSatisfy { !$0.clubName.isEmpty })
        #expect(calls.clubActivities.map(\.location) == Self.activities(of: fixture).map { $0.location?.text(in: .en) ?? "" })
    }

    @Test("the demo's clubs stay through a refresh, which sends nothing, and leaving the demo shows the stored ones")
    func clubsNeedNoRequest() async throws {
        let base = SettingsAPIStub.uniqueBaseURL()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SettingsAPIStub.self]
        let client = ClubAPIClient(
            baseURL: base, session: URLSession(configuration: configuration.refusingDemoRequests(with: DemoSeriesRefusal.self))
        )
        let root = FileManager.default.temporaryDirectory.appending(path: "DemoClubs-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let files = ClubFiles(folders: CacheFolders(root: root))
        let directory = ClubDirectory(files: files, client: client, chinese: { false })
        let feed = ClubActivities(files: files, client: client, subscriptions: ClubSubscriptions(), directory: directory)
        DemoSeriesRefusal.series.startDemo()
        defer { DemoSeriesRefusal.series.end() }
        let calls = DemoAccountTests.Calls()
        var account = DemoAccountTests.account(DemoAccountTests.Folder(), calls: calls)
        account.stores.showClubs = { clubs, activities in
            directory.show(clubs)
            feed.show(activities)
        }
        account.stores.showStoredClubs = {
            directory.showStored()
            feed.showStored()
        }

        account.write(try #require(account.fixture), for: DemoSeriesRefusal.series.currentSignIn)
        await directory.refresh()
        await feed.refresh()

        #expect(directory.clubs.count == account.fixture?.clubs?.count)
        #expect(directory.failure == nil)
        #expect(feed.activities.count == Self.activities(of: try #require(account.fixture)).count)
        #expect(SettingsAPIStub.requests(under: base).isEmpty)

        SecureStore.$sharedForTesting.withValue(MemoryKeychain.locked()) { account.leave(for: testSignIn, afterCurrentDemo: true) }
        #expect(directory.clubs.isEmpty)
        #expect(feed.activities.isEmpty)
    }

    @Test("a club fetch of the account before, answered after the demo shows its clubs, keeps nothing")
    func aClubFetchUnderWayKeepsNothing() async throws {
        let base = SettingsAPIStub.uniqueBaseURL()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SettingsAPIStub.self]
        let client = ClubAPIClient(baseURL: base, session: URLSession(configuration: configuration))
        let root = FileManager.default.temporaryDirectory.appending(path: "DemoClubs-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let files = ClubFiles(folders: CacheFolders(root: root))
        let directory = ClubDirectory(files: files, client: client, chinese: { false })
        let feed = ClubActivities(files: files, client: client, subscriptions: ClubSubscriptions(), directory: directory)
        let envelope = { (rows: [[String: Any]]) in
            try JSONSerialization.data(withJSONObject: ["success": true, "data": rows, "error": NSNull(), "meta": NSNull()])
        }
        let day = TaipeiTime.dayKey(for: AppClock.now())
        let answered = SettingsAPIStub.ReplyGate()
        SettingsAPIStub.enqueue(
            .init(statusCode: 200, body: try envelope([["id": 1, "name": "籃球社", "en_name": "Basketball Club"]]), gate: answered),
            for: base.appending(path: "clubs")
        )
        SettingsAPIStub.enqueue(
            .init(
                statusCode: 200,
                body: try envelope([[
                    "id": 7, "name": "練球", "club_id": 1, "club_name": "籃球社", "date": day, "end_date": day,
                    "start_time": "18:00:00", "end_time": "20:00:00", "location": "", "type": "活動", "content": "",
                ]]),
                gate: answered
            ),
            for: base.appending(path: "activities")
        )
        var account = DemoAccountTests.account(DemoAccountTests.Folder())
        account.stores.showClubs = { clubs, activities in
            directory.show(clubs)
            feed.show(activities)
        }

        let fetches = Task {
            async let clubs: Void = directory.refresh()
            await feed.refresh()
            await clubs
        }
        try await waitUntil { SettingsAPIStub.requests(under: base).count == 2 }
        account.write(try #require(account.fixture), for: DemoAccountTests.demoSignIn())
        answered.open()
        answered.open()
        await fetches.value

        #expect(Set(directory.clubs.map(\.id)) == Set((account.fixture?.clubs ?? []).map(\.id)))
        #expect(directory.failure == nil)
        #expect(Set(feed.activities.map(\.id)) == Set(Self.activities(of: try #require(account.fixture)).map(\.id)))
        #expect(files.loadActivities() == nil)
    }

    @Test("a club fetch the demo refused leaves no failure once the stored directory shows again")
    func theStoredDirectoryShowsWithoutTheDemosFailure() async {
        let base = SettingsAPIStub.uniqueBaseURL()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SettingsAPIStub.self]
        let client = ClubAPIClient(
            baseURL: base, session: URLSession(configuration: configuration.refusingDemoRequests(with: DemoSeriesRefusal.self))
        )
        let root = FileManager.default.temporaryDirectory.appending(path: "DemoClubs-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = ClubDirectory(files: ClubFiles(folders: CacheFolders(root: root)), client: client, chinese: { false })
        DemoSeriesRefusal.series.startDemo()
        defer { DemoSeriesRefusal.series.end() }

        await directory.refresh()
        #expect(directory.failure != nil)
        directory.showStored()

        #expect(directory.failure == nil)
        #expect(!directory.isUnderMaintenance)
    }

    @Test("the demo's course changes stay through a refresh, which sends nothing, and leaving the demo drops them")
    func courseChangesNeedNoRequest() async throws {
        try await withExclusiveRealDefaults {
            let saved = (Defaults[.courseChanges], Defaults[.courseChangesVersion])
            defer {
                Defaults[.courseChanges, for: testSignIn] = saved.0
                Defaults[.courseChangesVersion, for: testSignIn] = saved.1
            }
            let base = SettingsAPIStub.uniqueBaseURL()
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [SettingsAPIStub.self]
            let store = CourseChangeStore(
                session: URLSession(configuration: configuration.refusingDemoRequests(with: DemoSeriesRefusal.self)),
                baseURL: { base }, hasCompletedOnboarding: { true }
            )
            DemoSeriesRefusal.series.startDemo()
            defer { DemoSeriesRefusal.series.end() }
            let account = DemoAccountTests.account(DemoAccountTests.Folder(), courseChanges: { store.replaceFeed($0, for: $1) })
            let revision = store.revision

            account.write(try #require(account.fixture), for: DemoSeriesRefusal.series.currentSignIn)
            let written = Defaults[.courseChanges]
            #expect(await store.refresh(for: DemoSeriesRefusal.series.currentSignIn) == false)

            #expect(store.revision != revision)
            #expect(Defaults[.courseChanges] == written)
            #expect(!CourseChanges.cached.days(courseNo: try #require(account.fixture?.courseChanges?.first?.courseNo)).isEmpty)
            #expect(SettingsAPIStub.requests(under: base).isEmpty)

            SecureStore.$sharedForTesting.withValue(MemoryKeychain.locked()) { account.leave(for: testSignIn, afterCurrentDemo: true) }
            #expect(CourseChanges.cached == .empty)
            #expect(Defaults[.courseChangesVersion].isEmpty)
        }
    }
}
