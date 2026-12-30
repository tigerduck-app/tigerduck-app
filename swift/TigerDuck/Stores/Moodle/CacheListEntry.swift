import Foundation

/// Data a page keeps on the device, for `CacheList` to load before the page is first opened.
struct CacheListEntry {
    /// Devices keep it in `CacheListLog`: never rename a released one.
    let name: String
    /// Raised when the page needs more than the copies stored so far hold; they then count as missing.
    var version = 1
    /// How old a copy gets before it is loaded again; nil loads it once.
    let lifetime: TimeInterval?
    let copies: [Copy]

    struct Copy {
        let id: Int
        let fetchedAt: () -> Date?
        /// Whether the copy stays as it is, however old or missing.
        var isKept: () -> Bool = { false }
        /// Loads the copy and stores it where the page does.
        let load: () async throws -> Void
    }
}

/// What `CacheList` remembers of an account. A later version of the app may have written it, so an
/// entry it does not know stays in it and a missing field takes its default.
nonisolated struct CacheListLog: Codable, Equatable {
    static let cacheName = "cache-list"
    private static let retry = FreshnessPolicy(lifetime: 24 * 60 * 60)

    private struct Version: Codable, Equatable {
        let number: Int
        let since: Date
    }

    private var triedAt: [String: Date] = [:]
    private var versions: [String: Version] = [:]

    init() {}

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        triedAt = try container.decodeIfPresent([String: Date].self, forKey: .triedAt) ?? [:]
        versions = try container.decodeIfPresent([String: Version].self, forKey: .versions) ?? [:]
    }

    func triesInLastDay(now: Date) -> Int {
        triedAt.values.count { !Self.retry.isDue(after: $0, now: now) }
    }

    mutating func follow(version: Int, of name: String, now: Date) {
        guard (versions[name]?.number ?? 1) < version else { return }
        versions[name] = Version(number: version, since: now)
        triedAt = triedAt.filter { !$0.key.hasPrefix(name + "/") }
    }

    mutating func tried(_ id: Int, of name: String, at now: Date) {
        triedAt = triedAt.filter { !Self.retry.isDue(after: $0.value, now: now) }
        triedAt["\(name)/\(id)"] = now
    }

    func isDue(_ id: Int, of name: String, fetchedAt: Date?, lifetime: TimeInterval?, now: Date) -> Bool {
        guard Self.retry.isDue(after: triedAt["\(name)/\(id)"], now: now) else { return false }
        guard let fetchedAt, fetchedAt >= versions[name]?.since ?? .distantPast else { return true }
        return lifetime.map { FreshnessPolicy(lifetime: $0).isDue(after: fetchedAt, now: now) } ?? false
    }
}
