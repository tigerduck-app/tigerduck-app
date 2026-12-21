import Defaults
import Foundation
import os

/// The Home settings the portal sets for this app and version (`GET /v4/app-home`): the greeting
/// rules, the order the Default icon follows, and whether it snows.
nonisolated struct AppHomeAnswer: Codable, Equatable, Sendable {
    let greetings: [GreetingRule]
    let iconOrder: [String]
    let snow: Bool

    enum CodingKeys: String, CodingKey {
        case greetings, snow
        case iconOrder = "icon_order"
    }

    init(greetings: [GreetingRule], iconOrder: [String], snow: Bool = false) {
        self.greetings = greetings
        self.iconOrder = iconOrder
        self.snow = snow
    }

    /// A backend before `snow`, and a copy stored before it, have no snow.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        greetings = try container.decode([GreetingRule].self, forKey: .greetings)
        iconOrder = try container.decode([String].self, forKey: .iconOrder)
        snow = (try? container.decodeIfPresent(Bool.self, forKey: .snow)) ?? false
    }
}

/// `start` and `end` are Taipei `HH:MM`; an end before the start runs past midnight and an equal
/// one is all day. `weekdays` are ISO 1 to 7, empty for every day; the dates are inclusive.
nonisolated struct GreetingRule: Codable, Equatable, Sendable {
    /// The weights the portal accepts; a rule outside them is never drawn.
    static let weights = 1...100

    let id: Int
    let start: String
    let end: String
    let weekdays: [Int]
    let dateFrom: String?
    let dateTo: String?
    let weight: Int
    let textZh: String
    let textEn: String

    enum CodingKeys: String, CodingKey {
        case id, start, end, weekdays, weight
        case dateFrom = "date_from"
        case dateTo = "date_to"
        case textZh = "text_zh"
        case textEn = "text_en"
    }
}

/// The last answer, its ETag, and when this device last fetched it, a 304 included.
nonisolated struct AppHomeCopy: Codable, Equatable, Sendable {
    var answer: AppHomeAnswer
    var etag: String?
    var fetchedAt: Date

    /// A copy not fetched for this long is no longer shown.
    static let shown = FreshnessPolicy(lifetime: 7 * 24 * 3600)
}

@MainActor
enum AppHomeFetch {
    private static var running: Task<Void, Never>?
    private static var endpointGeneration = 0
    private static var version: String { AppVersion.bundleShortVersion ?? "0" }

    /// Revalidates at launch and on every return to the app, so a portal change shows on the next
    /// return; an unchanged answer costs a 304.
    static func refresh(
        now: Date = AppClock.now(), client: BackendClient = BackendClient(session: .shared)
    ) async {
        if let running { return await running.value }
        let stored = Defaults[.appHome]
        let task = Task { await fetch(over: stored, now: now, client: client) }
        running = task
        await task.value
        if running == task { running = nil }
    }

    /// The copy and its ETag belong to the backend that answered; the next refresh fetches anew.
    static func endpointDidChange() {
        endpointGeneration += 1
        running = nil
        Defaults[.appHome] = nil
    }

    private static func fetch(over stored: AppHomeCopy?, now: Date, client: BackendClient) async {
        let generation = endpointGeneration
        var request = BackendRequest("GET", "app-home")
        request.authenticated = false
        request.query = [
            URLQueryItem(name: "platform", value: PushDeviceClass.platform(for: PushDeviceClass.resolvedForBuild)),
            URLQueryItem(name: "app_version", value: version),
        ]
        do {
            let answer = try await client.revalidate(request, etag: stored?.etag)
            guard generation == endpointGeneration else { return }
            guard let answer else {
                if var stored {
                    stored.fetchedAt = now
                    Defaults[.appHome] = stored
                }
                return
            }
            let decoded = try JSONDecoder().decode(AppHomeAnswer.self, from: answer.copy.body)
            Defaults[.appHome] = AppHomeCopy(answer: decoded, etag: answer.copy.etag, fetchedAt: now)
        } catch {
            AppLogger.network.info("app-home fetch failed: \(error, privacy: .private)")
        }
    }
}
