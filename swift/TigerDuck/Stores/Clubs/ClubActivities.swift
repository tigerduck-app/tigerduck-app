import Defaults
import Foundation
import TigerDuckCore

/// An activity of a subscribed club on one Taipei day, with what the class table draws and shows.
nonisolated struct ClubOccurrence: Identifiable, Equatable, Sendable {
    /// The activity's id.
    let id: Int
    let clubID: Int
    /// The club's name in the interface's language.
    let clubName: String
    /// `0xRRGGBB`.
    let color: UInt32
    /// The club's place in the user's order, 0 first; where two clubs overlap, the lower one shows.
    let priority: Int
    /// `yyyy-MM-dd`.
    let day: String
    /// Minutes after midnight, Taipei time.
    let start: Int
    let end: Int
    let location: String
    let kind: ClubActivityKind
    let name: String
    let content: String
    var isIgnored = false
}

/// The school-wide club activity feed as last fetched, which the class table refreshes with its
/// own data and filters to the subscribed clubs.
@MainActor
@Observable
final class ClubActivities {
    static let shared = ClubActivities()

    private(set) var activities: [ClubActivity] = []
    /// The activities this account ignores, by id, with each one's day. They stay on this device,
    /// and one whose day has passed is dropped.
    private(set) var ignored: [Int: String]
    @ObservationIgnored private let files: ClubFiles
    @ObservationIgnored private let client: ClubAPIClient
    @ObservationIgnored let subscriptions: ClubSubscriptions
    @ObservationIgnored private let directory: ClubDirectory
    @ObservationIgnored private var etag: String?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var demoGeneration = 0

    init(
        files: ClubFiles = ClubFiles(),
        client: ClubAPIClient = ClubAPIClient(),
        subscriptions: ClubSubscriptions = .shared,
        directory: ClubDirectory = .shared
    ) {
        self.files = files
        self.client = client
        self.subscriptions = subscriptions
        self.directory = directory
        ignored = Self.storedIgnored(from: AppClock.now())
        showStored()
    }

    func setIgnored(_ ignore: Bool, _ activity: ClubOccurrence, for signIn: SignIn) {
        guard signIn.isCurrent, (ignored[activity.id] == activity.day) != ignore else { return }
        var next = Self.storedIgnored(from: AppClock.now())
        next[activity.id] = ignore ? activity.day : nil
        ignored = next
        Defaults[.ignoredClubActivities, for: signIn] = Self.storable(next)
    }

    func dropPassedIgnores(for signIn: SignIn) {
        guard signIn.isCurrent else { return }
        let kept = Self.storedIgnored(from: AppClock.now())
        if kept.count != Defaults[.ignoredClubActivities, for: signIn].count {
            Defaults[.ignoredClubActivities, for: signIn] = Self.storable(kept)
        }
    }

    private static func storable(_ ignored: [Int: String]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: ignored.map { (String($0), $1) })
    }

    private static func storedIgnored(from now: Date) -> [Int: String] {
        let read = Defaults[.ignoredClubActivities].compactMap { id, day in Int(id).map { ($0, day) } }
        return unpassed(Dictionary(read, uniquingKeysWith: { first, _ in first }), at: now)
    }

    private static func unpassed(_ ignored: [Int: String], at now: Date) -> [Int: String] {
        let today = TaipeiTime.dayKey(for: now)
        return ignored.filter { $0.value >= today }
    }

    func showStored() {
        let stored = files.loadActivities()
        let read = stored.flatMap { try? ClubAPIList<ClubActivity>.decode($0.body) }
        etag = read == nil ? nil : stored?.etag
        if (read ?? []) != activities { activities = read ?? [] }
    }

    /// The demo account's activities, which no server sends; the stored copy stays on disk, and a
    /// fetch already under way keeps nothing.
    func show(_ activities: [ClubActivity]) {
        demoGeneration += 1
        etag = nil
        if activities != self.activities { self.activities = activities }
    }

    /// Asks whether the feed changed since the stored copy; a call during a fetch waits for it. A
    /// failed fetch keeps the stored copy.
    func refresh() async {
        if let refreshTask { return await refreshTask.value }
        let task = Task { await fetch() }
        refreshTask = task
        await task.value
        refreshTask = nil
    }

    private func fetch() async {
        let generation = demoGeneration
        do {
            guard let copy = try await client.activities(etag: etag), generation == demoGeneration else { return }
            let read = try ClubAPIList<ClubActivity>.decode(copy.body)
            files.saveActivities(copy)
            etag = copy.etag
            if read != activities { activities = read }
        } catch {
            if ClubAPIClient.isWorthReporting(error) {
                AppLogger.captureError(error, context: ["service": "clubActivitiesRefresh"])
            }
        }
    }

    /// The activities of subscribed clubs on `days`, by day, start and priority. Only an activity
    /// that starts and ends on one day with both times has a place (`ClubActivity.oneDay`).
    /// With `shared`, the activities of those clubs instead, as on a pen pal's class table: what
    /// the student ignores is about their own.
    func occurrences(on days: [Date], of shared: [(id: Int, color: UInt32)]? = nil) -> [ClubOccurrence] {
        Self.occurrences(
            of: activities,
            on: Set(days.map(TaipeiTime.dayKey(for:))),
            clubs: shared ?? subscriptions.subscribedIDs.map { ($0, subscriptions.color(of: $0)) },
            names: Dictionary(directory.clubs.map { ($0.id, directory.displayName(of: $0)) }, uniquingKeysWith: { first, _ in first }),
            ignored: shared == nil ? Self.unpassed(ignored, at: AppClock.now()) : [:]
        )
    }

    /// `clubs` are the subscribed clubs, highest priority first; a club `names` lacks keeps the
    /// feed's Chinese name.
    nonisolated static func occurrences(
        of activities: [ClubActivity], on days: Set<String>, clubs: [(id: Int, color: UInt32)], names: [Int: String],
        ignored: [Int: String] = [:]
    ) -> [ClubOccurrence] {
        let priority = Dictionary(clubs.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        return activities.compactMap { activity -> ClubOccurrence? in
            guard let rank = priority[activity.clubID], let placed = activity.oneDay, days.contains(placed.day) else { return nil }
            return ClubOccurrence(
                id: activity.id, clubID: activity.clubID, clubName: names[activity.clubID] ?? activity.clubName,
                color: clubs[rank].color, priority: rank, day: placed.day, start: placed.start, end: placed.end,
                location: activity.location, kind: activity.kind, name: activity.name, content: activity.content,
                isIgnored: ignored[activity.id] == placed.day
            )
        }
        .sorted { ($0.day, $0.start, $0.priority, $0.id) < ($1.day, $1.start, $1.priority, $1.id) }
    }
}

extension ClubActivities: AccountScoped {
    static func forgetAccount(in storage: AccountStorage) {
        Defaults.reset(.ignoredClubActivities)
        shared.ignored = [:]
    }
}
