import Defaults
import Foundation
import Testing
@testable import TigerDuck

/// Home's greeting from the portal's rules (`GET /v4/app-home`).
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
        #expect(Greeting.text(at: fetched.addingTimeInterval(Greeting.staleAfter), home: home, device: "d", language: .zh) == nil)
        #expect(Greeting.text(at: fetched, home: nil, device: "d", language: .zh) == nil)
    }

    @Test("the answer is fetched once a Taipei day, and a 304 keeps the copy for another day")
    func theAnswerIsFetchedOnceADay() async throws {
        try await withExclusiveRealDefaults {
            let saved = Defaults[.appHome]
            defer { Defaults[.appHome] = saved }
            Defaults[.appHome] = nil
            let baseURL = SettingsAPIStub.uniqueBaseURL()
            var components = try #require(URLComponents(url: baseURL.appendingPathComponent("app-home"), resolvingAgainstBaseURL: false))
            components.queryItems = [
                URLQueryItem(name: "platform", value: PushDeviceClass.platform(for: PushDeviceClass.resolvedForBuild)),
                URLQueryItem(name: "app_version", value: AppVersion.bundleShortVersion ?? "0"),
            ]
            let url = try #require(components.url)
            let body = #"{"greetings":[],"icon_order":["TigerDuckChristmas"],"fetched_at":"2026-12-02T00:00:00Z"}"#
            SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(body.utf8), headerFields: ["ETag": "\"v1\""]), for: url)
            SettingsAPIStub.enqueue(.init(statusCode: 304, body: Data()), for: url)
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [SettingsAPIStub.self]
            let client = BackendClient(baseURL: { baseURL }, session: URLSession(configuration: config))
            let morning = Date(timeIntervalSince1970: 1_796_169_600)

            await AppHomeFetch.refreshIfStale(now: morning, client: client)
            await AppHomeFetch.refreshIfStale(now: morning.addingTimeInterval(3600), client: client)
            await AppHomeFetch.refreshIfStale(now: morning.addingTimeInterval(86_400), client: client)

            let sent = SettingsAPIStub.requests(for: url)
            #expect(sent.count == 2)
            #expect(sent.last?.value(forHTTPHeaderField: "If-None-Match") == "\"v1\"")
            #expect(Defaults[.appHome]?.answer.iconOrder == ["TigerDuckChristmas"])
            #expect(Defaults[.appHome]?.fetchedAt == morning.addingTimeInterval(86_400))
        }
    }
}
