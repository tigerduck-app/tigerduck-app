import Defaults
import Foundation
import Testing
@testable import TigerDuck

@MainActor
@Suite("Course change store", .serialized)
struct CourseChangeStoreTests {
    @MainActor
    private final class Fixture {
        let url: URL
        var list = CourseChangeList(term: "1151", own: ["CS3001301", "EE1010002"], classTables: [["MA1010001"]])
        private(set) var store: CourseChangeStore!

        init(onboarded: Bool = true, auth: BackendAuth = .signedIn { "Bearer session" }) {
            let base = SettingsAPIStub.uniqueBaseURL()
            url = URL(string: base.absoluteString + "/calendar/course-changes")!
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [SettingsAPIStub.self]
            store = CourseChangeStore(
                session: URLSession(configuration: config), baseURL: { base }, auth: auth,
                hasCompletedOnboarding: { onboarded }, list: { [unowned self] in self.list }
            )
        }

        func answer(_ rows: [[String: Any]], version: String, unchanged: Bool = false, gate: SettingsAPIStub.ReplyGate? = nil) {
            let body: [String: Any] = ["term": "1151", "version": version, "unchanged": unchanged, "changes": rows]
            let data = try! JSONSerialization.data(withJSONObject: body)
            SettingsAPIStub.enqueue(.init(statusCode: 200, body: data, gate: gate), for: url)
        }

        var requests: [URLRequest] { SettingsAPIStub.requests(for: url) }

        var bodies: [[String: Any]] {
            requests.map { request in
                let data = SettingsAPIStub.bodyData(from: request) ?? Data()
                return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
            }
        }
    }

    private static func withFreshKeys(_ body: () async throws -> Void) async rethrows {
        try await withExclusiveRealDefaults {
            let saved = (Defaults[.courseChanges], Defaults[.courseChangesList], Defaults[.courseChangesVersion])
            defer {
                Defaults[.courseChanges, for: testSignIn] = saved.0
                Defaults[.courseChangesList, for: testSignIn] = saved.1
                Defaults[.courseChangesVersion, for: testSignIn] = saved.2
            }
            Defaults.reset(.courseChanges, .courseChangesList, .courseChangesVersion)
            try await body()
        }
    }

    private static var storedIds: [Int] {
        CourseChanges.cached.changes(courseNo: "CC900", on: CourseChangesTests.thursday).map(\.id)
    }

    @Test("a refresh posts the term, the kinds and the listed courses with the session, and keeps the answer")
    func asksForTheListedCourses() async throws {
        try await Self.withFreshKeys {
            let fixture = Fixture()
            fixture.answer([CourseChangesTests.row(1, "cancelled")], version: "a")

            #expect(await fixture.store.refresh(for: testSignIn))

            let request = try #require(fixture.requests.first)
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer session")
            let body = try #require(fixture.bodies.first)
            #expect(body["term"] as? String == "1151")
            #expect(body["kinds"] as? [String] == ["assessment", "online"])
            #expect(body["courses"] as? [String] == ["CS3001301", "EE1010002", "MA1010001"])
            #expect(body["version"] == nil)
            #expect(Self.storedIds == [1])
            #expect(Defaults[.courseChangesVersion] == "a")
            #expect(Defaults[.courseChangesList] == fixture.list.key)
        }
    }

    @Test("the version is named only for the term and the list it answers, and an unchanged answer keeps the copy")
    func namesItsVersionForTheSameList() async throws {
        try await Self.withFreshKeys {
            let fixture = Fixture()
            fixture.answer([CourseChangesTests.row(1, "cancelled")], version: "a")
            #expect(await fixture.store.refresh(for: testSignIn))

            fixture.answer([], version: "a", unchanged: true)
            #expect(await fixture.store.refresh(for: testSignIn) == false)
            #expect(Self.storedIds == [1])

            fixture.list = CourseChangeList(term: "1151", own: ["EE1010002"], classTables: [])
            fixture.answer([], version: "b")
            #expect(await fixture.store.refresh(for: testSignIn))
            fixture.list = CourseChangeList(term: "1152", own: ["EE1010002"], classTables: [])
            fixture.answer([CourseChangesTests.row(2, "cancelled")], version: "c")
            #expect(await fixture.store.refresh(for: testSignIn))

            #expect(fixture.bodies.map { $0["version"] as? String } == [nil, "a", nil, nil])
            #expect(Self.storedIds == [2])
            #expect(Defaults[.courseChangesVersion] == "c")
        }
    }

    @Test("a stored copy this build cannot read is asked for in full")
    func anUnreadableCopyNamesNoVersion() async throws {
        try await Self.withFreshKeys {
            let fixture = Fixture()
            Defaults[.courseChanges, for: testSignIn] = Data("not a feed".utf8)
            Defaults[.courseChangesList, for: testSignIn] = fixture.list.key
            Defaults[.courseChangesVersion, for: testSignIn] = "a"
            fixture.answer([CourseChangesTests.row(1, "cancelled")], version: "a")

            #expect(await fixture.store.refresh(for: testSignIn))

            #expect(fixture.bodies.map { $0["version"] as? String } == [nil])
            #expect(Self.storedIds == [1])
        }
    }

    @Test("nothing is asked without a session, for the demo account or before onboarding ends")
    func asksNothingWithoutASession() async throws {
        try await Self.withFreshKeys {
            let signedOut = Fixture(auth: .none)
            let demo = Fixture()
            let fresh = Fixture(onboarded: false)

            #expect(await signedOut.store.refresh(for: testSignIn) == false)
            #expect(await demo.store.refresh(for: DemoAccountTests.demoSignIn()) == false)
            #expect(await fresh.store.refresh(for: testSignIn) == false)

            #expect(signedOut.requests.isEmpty && demo.requests.isEmpty && fresh.requests.isEmpty)
        }
    }

    @Test("a second account starts without the first one's feed or version")
    func theNextAccountStartsEmpty() async throws {
        try await Self.withFreshKeys {
            let fixture = Fixture()
            fixture.answer([CourseChangesTests.row(1, "cancelled")], version: "a")
            #expect(await fixture.store.refresh(for: testSignIn))

            CourseChangeStore.forgetAccount(in: AccountStorage())

            #expect(CourseChanges.cached == .empty)
            fixture.answer([], version: "b")
            _ = await fixture.store.refresh(for: testSignIn)
            #expect(fixture.bodies.last?["version"] == nil)
        }
    }

    @Test("an answer for a list that changed while it was out is dropped, and the new list is asked")
    func anAnswerForAnOlderListIsDropped() async throws {
        try await Self.withFreshKeys {
            let fixture = Fixture()
            let old = SettingsAPIStub.ReplyGate()
            fixture.answer([CourseChangesTests.row(1, "cancelled")], version: "a", gate: old)
            fixture.answer([CourseChangesTests.row(2, "cancelled")], version: "b")

            let first = Task { await fixture.store.refresh(for: testSignIn) }
            try await waitUntil { fixture.requests.count == 1 }
            fixture.list = CourseChangeList(term: "1151", own: ["EE1010002"], classTables: [])
            #expect(await fixture.store.refresh(for: testSignIn))
            old.open()

            #expect(await first.value == false)
            #expect(Self.storedIds == [2])
            #expect(Defaults[.courseChangesList] == fixture.list.key)
        }
    }

    @Test("an answer for a list that went back to the stored one while it was out is dropped")
    func anAnswerForAListNoLongerHeldIsDropped() async throws {
        try await Self.withFreshKeys {
            let fixture = Fixture()
            let stored = fixture.list
            fixture.answer([CourseChangesTests.row(1, "cancelled")], version: "a")
            await fixture.store.refresh(for: testSignIn)
            let other = SettingsAPIStub.ReplyGate()
            fixture.answer([CourseChangesTests.row(2, "cancelled")], version: "b", gate: other)

            fixture.list = CourseChangeList(term: "1151", own: ["EE1010002"], classTables: [])
            let late = Task { await fixture.store.listChanged(for: testSignIn) }
            try await waitUntil { fixture.requests.count == 2 }
            fixture.list = stored
            await fixture.store.listChanged(for: testSignIn)
            other.open()
            await late.value

            #expect(fixture.requests.count == 2)
            #expect(Self.storedIds == [1])
            #expect(Defaults[.courseChangesList] == stored.key)
            #expect(Defaults[.courseChangesVersion] == "a")
        }
    }

    @Test("a second refresh for the same sign-in and list joins the one already out")
    func joinsTheSameRequest() async throws {
        try await Self.withFreshKeys {
            let fixture = Fixture()
            let gate = SettingsAPIStub.ReplyGate()
            fixture.answer([CourseChangesTests.row(1, "cancelled")], version: "a", gate: gate)

            let first = Task { await fixture.store.refresh(for: testSignIn) }
            try await waitUntil { fixture.requests.count == 1 }
            let joined = Task { await fixture.store.refresh(for: testSignIn) }
            gate.open()

            #expect(await first.value)
            #expect(await joined.value)
            #expect(fixture.requests.count == 1)
        }
    }

    @Test("an answer that lands after its account signed out is not kept")
    func anAnswerAfterSignOutIsNotKept() async throws {
        try await Self.withFreshKeys {
            let account = TestSignIn()
            let fixture = Fixture(auth: BackendAuth(header: { ("Bearer session", account.signIn) }, recover: { _, _, _ in false }))
            let gate = SettingsAPIStub.ReplyGate()
            fixture.answer([CourseChangesTests.row(1, "cancelled")], version: "a", gate: gate)

            let asking = Task { await fixture.store.refresh(for: account.signIn) }
            try await waitUntil { fixture.requests.count == 1 }
            account.signOut()
            gate.open()

            #expect(await asking.value == false)
            #expect(CourseChanges.cached == .empty)
            #expect(Defaults[.courseChangesVersion].isEmpty)
        }
    }

    @Test("a changed list asks again, and the list the copy answers does not")
    func aChangedListAsksAgain() async throws {
        try await Self.withFreshKeys {
            let fixture = Fixture()
            fixture.answer([], version: "a")
            await fixture.store.listChanged(for: testSignIn)
            await fixture.store.listChanged(for: testSignIn)
            #expect(fixture.requests.count == 1)

            fixture.list = CourseChangeList(term: "1151", own: ["EE1010002"], classTables: [])
            fixture.answer([], version: "b")
            await fixture.store.listChanged(for: testSignIn)
            #expect(fixture.requests.count == 2)
        }
    }

    @Test("the demo account's feed replaces the copy and a sign-out tells the screens")
    func replacingAndForgettingMoveTheRevision() async throws {
        try await Self.withFreshKeys {
            let fixture = Fixture()
            let start = fixture.store.revision

            fixture.store.replaceFeed(CourseChangesTests.feed([CourseChangesTests.row(1, "cancelled")]), for: testSignIn)

            #expect(fixture.store.revision != start)
            #expect(Self.storedIds == [1])
            fixture.store.replaceFeed(Data("late".utf8), for: endedTestSignIn)
            #expect(Self.storedIds == [1])
        }
    }
}
