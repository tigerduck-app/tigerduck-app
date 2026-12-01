import Defaults
import Foundation
import TigerDuckCore
import os

/// The Home settings the portal sets for this app and version (`GET /v4/app-home`): the greeting
/// rules and the order the Default icon follows.
nonisolated struct AppHomeAnswer: Codable, Equatable, Sendable {
    let greetings: [GreetingRule]
    let iconOrder: [String]

    enum CodingKeys: String, CodingKey {
        case greetings
        case iconOrder = "icon_order"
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

/// The last answer, its ETag, and when and for which app version this device last fetched it, a
/// 304 included.
nonisolated struct AppHomeCopy: Codable, Equatable, Sendable {
    var answer: AppHomeAnswer
    var etag: String?
    var fetchedAt: Date
    var appVersion: String?

    /// A copy not fetched for this long is no longer shown.
    static let shown = FreshnessPolicy(lifetime: 7 * 24 * 3600)
}

@MainActor
enum AppHomeFetch {
    private static var running: Task<Void, Never>?
    private static var endpointGeneration = 0
    private static var version: String { AppVersion.bundleShortVersion ?? "0" }

    /// Fetches once a Taipei day and after an update, at launch or on a return to the app.
    static func refreshIfStale(
        now: Date = AppClock.now(), client: BackendClient = BackendClient(session: .shared)
    ) async {
        if let running { return await running.value }
        let stored = Defaults[.appHome]
        if let stored, stored.appVersion == version,
           TaipeiTime.dayKey(for: stored.fetchedAt) == TaipeiTime.dayKey(for: now) { return }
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
                    stored.appVersion = version
                    Defaults[.appHome] = stored
                }
                return
            }
            let decoded = try JSONDecoder().decode(AppHomeAnswer.self, from: answer.copy.body)
            Defaults[.appHome] = AppHomeCopy(answer: decoded, etag: answer.copy.etag, fetchedAt: now, appVersion: version)
        } catch {
            AppLogger.network.info("app-home fetch failed: \(error, privacy: .private)")
        }
    }
}
