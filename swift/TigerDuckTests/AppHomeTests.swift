import Defaults
import Foundation
import Testing
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct AppHomeTests {
    private final class Token {}

    private struct Vectors: Decodable {
        struct Case: Decodable {
            let date: String
            let time: String
            let device: String
            let rule: Int?
            let days: [String?]
        }

        let rules: [GreetingRule]
        let cases: [Case]
    }

    private static func vectors() throws -> Vectors {
        let url = try #require(Bundle(for: Token.self).url(forResource: "GreetingVectors", withExtension: "json"))
        return try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
    }

    private static func appHomeURL(_ baseURL: URL) -> URL? {
        var components = URLComponents(url: baseURL.appendingPathComponent("app-home"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "platform", value: PushDeviceClass.platform(for: PushDeviceClass.resolvedForBuild)),
            URLQueryItem(name: "app_version", value: AppVersion.bundleShortVersion ?? "0"),
        ]
        return components?.url
    }

    private static func client(_ baseURL: URL) -> BackendClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        return BackendClient(baseURL: { baseURL }, session: URLSession(configuration: config))
    }

    private static func moment(_ date: String, _ time: String) -> Greeting.Moment {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        return Greeting.Moment(day: date, minute: parts[0] * 60 + parts[1])
    }

    @Test("each rule's window day and the drawn rule match the portal's answers")
    func theDrawMatchesThePortal() throws {
        let vectors = try Self.vectors()
        #expect(vectors.cases.count > 100)
        for item in vectors.cases {
            let moment = Self.moment(item.date, item.time)
            #expect(vectors.rules.map { Greeting.windowDay($0, at: moment) } == item.days, "\(item.date) \(item.time)")
            #expect(Greeting.draw(vectors.rules, at: moment, device: item.device)?.id == item.rule,
                    "\(item.date) \(item.time) \(item.device)")
        }
    }

    @Test("a moment is read on Taipei's clock, whose day begins at 16:00 UTC")
    func aMomentIsTaipeiTime() {
        #expect(Greeting.Moment(Date(timeIntervalSince1970: 1_796_140_740)) == Greeting.Moment(day: "2026-12-01", minute: 23 * 60 + 59))
        #expect(Greeting.Moment(Date(timeIntervalSince1970: 1_796_140_800)) == Greeting.Moment(day: "2026-12-02", minute: 0))
    }

    @Test("Chinese and Cantonese show the Chinese text, English the English text, other languages neither")
    func eachLanguageTakesItsText() {
        #expect(["zh-Hant", "zh-Hans", "zh-TW", "yue-Hant"].map(Greeting.language(ofTag:)) == Array(repeating: .zh, count: 4))
        #expect(["en", "en-GB"].map(Greeting.language(ofTag:)) == [.en, .en])
        #expect(["ja", "ko", "fr"].allSatisfy { Greeting.language(ofTag: $0) == nil })
    }

    @Test("a matching rule shows its text until the copy is seven days old")
    func aCopyStaysForSevenDays() throws {
        let rule = GreetingRule(
            id: 1, start: "00:00", end: "00:00", weekdays: [], dateFrom: nil, dateTo: nil, weight: 1,
            textZh: "你好", textEn: "Hello"
        )
        let fetched = Date(timeIntervalSince1970: 1_796_000_000)
        let home = AppHomeCopy(answer: AppHomeAnswer(greetings: [rule], iconOrder: []), etag: nil, fetchedAt: fetched)

        #expect(Greeting.text(at: fetched, home: home, device: "d", language: .zh) == "你好")
        #expect(Greeting.text(at: fetched, home: home, device: "d", language: .en) == "Hello")
        #expect(Greeting.text(at: fetched, home: home, device: "d", language: nil) == nil)
        #expect(Greeting.text(at: fetched.addingTimeInterval(AppHomeCopy.shown.lifetime), home: home, device: "d", language: .zh) == nil)
        #expect(Greeting.text(at: fetched, home: nil, device: "d", language: .zh) == nil)
    }

    @Test("a rule with an unreadable time never matches, and an empty text keeps the built-in greeting")
    func malformedRulesKeepTheBuiltInGreeting() {
        func rule(start: String, end: String, zh: String = "你好") -> GreetingRule {
            GreetingRule(id: 1, start: start, end: end, weekdays: [], dateFrom: nil, dateTo: nil, weight: 1, textZh: zh, textEn: "Hello")
        }
        let moment = Self.moment("2026-12-02", "12:00")
        #expect(Greeting.windowDay(rule(start: "noon", end: "13:00"), at: moment) == nil)
        #expect(Greeting.windowDay(rule(start: "", end: ""), at: moment) == nil)
        #expect(Greeting.windowDay(rule(start: "25:00", end: "25:00"), at: moment) == nil)
        let home = AppHomeCopy(
            answer: AppHomeAnswer(greetings: [rule(start: "00:00", end: "00:00", zh: "")], iconOrder: []), etag: nil, fetchedAt: .now
        )
        #expect(Greeting.text(at: .now, home: home, device: "d", language: .zh) == nil)
        #expect(Greeting.text(at: .now, home: home, device: "d", language: .en) == "Hello")
    }

    @Test("a rule whose weight the portal would refuse is never drawn")
    func aWeightOutsideThePortalsRangeIsSkipped() {
        let rules = [0, 101, Int.max].enumerated().map { index, weight in
            GreetingRule(
                id: index, start: "00:00", end: "00:00", weekdays: [], dateFrom: nil, dateTo: nil, weight: weight,
                textZh: "你好", textEn: "Hello"
            )
        }
        #expect(Greeting.draw(rules, at: Self.moment("2026-12-02", "12:00"), device: "d") == nil)
    }

    @Test("every refresh revalidates, a 304 keeps the copy, and a portal change arrives the same day")
    func everyRefreshRevalidates() async throws {
        try await withExclusiveRealDefaults {
            let saved = Defaults[.appHome]
            defer { Defaults[.appHome] = saved }
            Defaults[.appHome] = nil
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            let url = try #require(Self.appHomeURL(baseURL))
            let first = #"{"greetings":[],"icon_order":["TigerDuckChristmas"],"fetched_at":"2026-12-02T00:00:00Z"}"#
            let changed = #"{"greetings":[],"icon_order":["Naihu"],"fetched_at":"2026-12-02T00:02:00Z"}"#
            SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(first.utf8), headerFields: ["ETag": "\"v1\""]), for: url)
            SettingsAPIStub.enqueue(.init(statusCode: 304, body: Data()), for: url)
            SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(changed.utf8), headerFields: ["ETag": "\"v2\""]), for: url)
            let client = Self.client(baseURL)
            let morning = Date(timeIntervalSince1970: 1_796_169_600)

            await AppHomeFetch.refresh(now: morning, client: client)
            await AppHomeFetch.refresh(now: morning.addingTimeInterval(60), client: client)
            #expect(Defaults[.appHome]?.answer.iconOrder == ["TigerDuckChristmas"])
            #expect(Defaults[.appHome]?.fetchedAt == morning.addingTimeInterval(60))
            await AppHomeFetch.refresh(now: morning.addingTimeInterval(120), client: client)

            let sent = SettingsAPIStub.requests(for: url)
            #expect(sent.count == 3)
            #expect(sent.dropFirst().map { $0.value(forHTTPHeaderField: "If-None-Match") } == ["\"v1\"", "\"v1\""])
            #expect(Defaults[.appHome]?.answer.iconOrder == ["Naihu"])
            #expect(Defaults[.appHome]?.etag == "\"v2\"")
        }
    }

    @Test("a minimum above this version asks for an update, on a 304 of the next launch too; none, an older one or no answer does not")
    func aRaisedMinimumAsksForAnUpdate() async throws {
        try await withExclusiveRealDefaults {
            let saved = Defaults[.appHome]
            defer { Defaults[.appHome] = saved }
            let version = try #require(AppVersion.bundleShortVersion)
            for (minimums, asks) in [
                (#"{"apple":"999.0.0","play":null,"fdroid":null}"#, true),
                (#"{"apple":"\#(version)","play":"999.0.0","fdroid":null}"#, false),
                (#"{"apple":null}"#, false), (#""soon""#, false), ("null", false),
            ] {
                Defaults[.appHome] = nil
                let baseURL = SettingsAPIStub.uniqueBaseURL()
                let url = try #require(Self.appHomeURL(baseURL))
                let body = #"{"greetings":[],"icon_order":[],"minimum_versions":\#(minimums)}"#
                SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(body.utf8), headerFields: ["ETag": "\"v1\""]), for: url)
                SettingsAPIStub.enqueue(.init(statusCode: 304, body: Data()), for: url)
                SettingsAPIStub.enqueue(.init(statusCode: 503, body: Data()), for: url)
                var asked: [Bool] = []
                for _ in 0..<3 {
                    let launch = APIVersionGate(build: nil, reportedBuild: nil, storeReported: { _ in })
                    await AppHomeFetch.refresh(client: Self.client(baseURL), gate: launch, signIns: SignInSeries())
                    asked.append(launch.isRetired)
                }
                #expect(asked == [asks, asks, false], "\(minimums)")
                for (signIns, isDemo) in [(SignInSeries(), false), (SignInSeries(), true)] {
                    if isDemo { signIns.startDemo() }
                    let launch = APIVersionGate(build: nil, reportedBuild: nil, storeReported: { _ in })
                    AppHomeFetch.noteStoredMinimum(for: signIns.currentSignIn, gate: launch)
                    #expect(launch.isRetired == (asks && !isDemo), "\(minimums)")
                    SettingsAPIStub.enqueue(.init(statusCode: 304, body: Data()), for: url)
                    await AppHomeFetch.refresh(client: Self.client(baseURL), gate: launch, signIns: signIns)
                    #expect(launch.isRetired == (asks && !isDemo), "\(minimums)")
                }
            }
        }
    }

    @Test("a copy stored with the app version it was fetched for still decodes")
    func aCopyWithTheOldVersionFieldDecodes() throws {
        let stored = #"{"answer":{"greetings":[],"icon_order":["Naihu"]},"etag":"\"v1\"","fetchedAt":0,"appVersion":"4.1.1"}"#
        let copy = try JSONDecoder().decode(AppHomeCopy.self, from: Data(stored.utf8))
        #expect(copy.answer.iconOrder == ["Naihu"])
        #expect(copy.answer.snow == false)
        #expect(copy.etag == "\"v1\"")
    }

    @Test("snow from the backend survives storing the copy")
    func snowIsKept() throws {
        let answer = #"{"greetings":[],"icon_order":[],"snow":true}"#
        let decoded = try JSONDecoder().decode(AppHomeAnswer.self, from: Data(answer.utf8))
        let stored = try JSONDecoder().decode(AppHomeAnswer.self, from: JSONEncoder().encode(decoded))
        #expect(decoded.snow && stored.snow)
    }

    @Test("a new endpoint drops the copy, a late answer from the old one is not kept, and the next refresh fetches")
    func aNewEndpointFetchesAnew() async throws {
        try await withExclusiveRealDefaults {
            let saved = Defaults[.appHome]
            defer { Defaults[.appHome] = saved }
            Defaults[.appHome] = nil
            let morning = Date(timeIntervalSince1970: 1_796_169_600)
            let old = SettingsAPIStub.uniqueBaseURL(), new = SettingsAPIStub.uniqueBaseURL()
            let oldURL = try #require(Self.appHomeURL(old)), newURL = try #require(Self.appHomeURL(new))
            let late = SettingsAPIStub.ReplyGate()
            let body = #"{"greetings":[],"icon_order":["TigerDuckChristmas"],"fetched_at":"2026-12-02T00:00:00Z"}"#
            var held = SettingsAPIStub.StubResponse(statusCode: 200, body: Data(body.utf8), headerFields: ["ETag": "\"old\""])
            held.gate = late
            SettingsAPIStub.enqueue(held, for: oldURL)
            SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(#"{"greetings":[],"icon_order":[]}"#.utf8)), for: newURL)

            let pending = Task { await AppHomeFetch.refresh(now: morning, client: Self.client(old)) }
            try await waitUntil { SettingsAPIStub.requests(for: oldURL).count == 1 }
            AppHomeFetch.endpointDidChange()
            late.open()
            await pending.value
            #expect(Defaults[.appHome] == nil)

            await AppHomeFetch.refresh(now: morning.addingTimeInterval(60), client: Self.client(new))
            #expect(SettingsAPIStub.requests(for: newURL).count == 1)
            #expect(Defaults[.appHome]?.answer.iconOrder == [])
        }
    }
}
