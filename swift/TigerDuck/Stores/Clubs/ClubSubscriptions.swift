import Defaults
import Foundation
import SwiftUI
import TigerDuckCore

/// The account's club subscriptions: which clubs, in what priority, and the color of each. They
/// are not tied to a term, so they carry over to the next one. Each change is stamped, saved for
/// the sign-in it was made in, and handed to the sync through `onChange`.
@MainActor
@Observable
final class ClubSubscriptions: AccountScoped, StampedDocumentStore {
    static let shared = ClubSubscriptions()

    private(set) var document: ClubSubscriptionsDocument
    /// Runs after each change made on this device.
    @ObservationIgnored var onChange: (@MainActor () -> Void)?
    /// Runs when the account goes from no subscribed club to one, by a change here or one adopted
    /// from the server, as the club feed is fetched only while a club is subscribed.
    @ObservationIgnored var onFirstSubscription: (@MainActor () -> Void)?
    @ObservationIgnored private let palette: [UInt32]
    @ObservationIgnored private let now: () -> Date

    init(palette: [UInt32] = TigerDuckTheme.coursePaletteHexes, now: @escaping () -> Date = { Date() }) {
        self.palette = palette
        self.now = now
        document = Defaults[.clubSubscriptions].map(ClubSubscriptionsDocument.init(json:)) ?? ClubSubscriptionsDocument()
    }

    static func forgetAccount(in storage: AccountStorage) {
        shared.forget()
    }

    /// Drops the subscriptions and their unsent mark, saved and in memory.
    func forget() {
        Defaults.reset(.clubSubscriptions, .clubSubscriptionsPushPending)
        document = ClubSubscriptionsDocument()
    }

    /// Drops these clubs and what is kept of these activities, saved and in memory, and the unsent
    /// mark too `withUnsentMark`, leaving the others: the demo account's made-up clubs, which no
    /// server holds.
    func forget(_ ids: [Int], activities: [Int], withUnsentMark: Bool, for signIn: SignIn) {
        guard signIn.isCurrent else { return }
        var next = document
        for id in ids { next.clubs[id] = nil }
        for id in activities { next.ignored[id] = nil }
        next.order?.value.removeAll { ids.contains($0) }
        if next != document { save(next, for: signIn) }
        if withUnsentMark { Defaults[.clubSubscriptionsPushPending, for: signIn] = false }
    }

    /// The subscribed clubs, highest priority first.
    var subscribedIDs: [Int] { document.subscribedIDs }

    var hasSubscriptions: Bool { document.clubs.values.contains { $0.subscribed?.value == true } }

    func isSubscribed(_ id: Int) -> Bool { document.isSubscribed(id) }

    /// `0xRRGGBB`: the color picked or first given, or the club's default when there is none.
    func color(of id: Int) -> UInt32 {
        document.clubs[id]?.color?.value ?? Self.defaultColor(of: id, palette: palette)
    }

    func subscribe(_ id: Int, for signIn: SignIn) {
        let color = Self.defaultColor(of: id, palette: palette)
        change(for: signIn) { $0.subscribe(id, defaultColor: color, at: $1) }
    }

    func unsubscribe(_ id: Int, for signIn: SignIn) {
        change(for: signIn) { $0.unsubscribe(id, at: $1) }
    }

    /// Moves subscribed clubs as a list's `onMove` reports it, over `subscribedIDs`.
    func move(fromOffsets source: IndexSet, toOffset destination: Int, for signIn: SignIn) {
        var ids = subscribedIDs
        ids.move(fromOffsets: source, toOffset: destination)
        change(for: signIn) { $0.reorder(ids, at: $1) }
    }

    func setColor(_ color: UInt32, of id: Int, for signIn: SignIn) {
        change(for: signIn) { $0.setColor(color, of: id, at: $1) }
    }

    /// The activities this account ignores from today on, by id, with each one's day.
    var ignoredActivities: [Int: String] {
        document.ignoredDays(from: TaipeiTime.dayKey(for: AppClock.now()))
    }

    func setIgnored(_ ignore: Bool, activity id: Int, day: String, for signIn: SignIn) {
        change(for: signIn) { $0.setIgnored(ignore, activity: id, day: day, at: $1) }
    }

    /// Drops the expired ignores from this device's copy; the next change a device writes takes
    /// them off the server.
    func dropExpiredIgnores(for signIn: SignIn) {
        guard signIn.isCurrent else { return }
        let kept = document.unexpired(at: now())
        if kept != document { save(kept, for: signIn) }
    }

    /// Takes ignores the device held before the document carried them, as older than every change.
    func seedIgnores(_ days: [Int: String], for signIn: SignIn) {
        change(for: signIn) { next, _ in
            for (id, day) in days where next.ignored[id] == nil {
                next.ignored[id] = StampedValue(value: .init(isIgnored: true, day: day), at: .earliest)
            }
        }
    }

    /// Whether a change made here has yet to reach the server.
    var hasUnsentChanges: Bool { Defaults[.clubSubscriptionsPushPending] }

    /// Takes the document as the server now holds it. A change made here since the sync read the
    /// device's copy is stamped later and stays; once the two agree, nothing is left to send.
    func adopt(_ synced: ClubSubscriptionsDocument, for signIn: SignIn) {
        guard signIn.isCurrent else { return }
        let merged = ClubSubscriptionsDocument.merged(local: document, server: synced).unexpired(at: now())
        if merged != document { save(merged, for: signIn) }
        if merged == synced { Defaults[.clubSubscriptionsPushPending, for: signIn] = false }
    }

    /// 32-bit FNV-1a of the decimal id's UTF-8 bytes, modulo the palette, so that every device and
    /// the Android app give a club the same color.
    nonisolated static func defaultColor(of id: Int, palette: [UInt32]) -> UInt32 {
        palette[Int(TigerDuckTheme.fnv1a(String(id)) % UInt32(palette.count))]
    }

    private func change(
        for signIn: SignIn, _ edit: (inout ClubSubscriptionsDocument, ClubSubscriptionsDocument.Stamp) -> Void
    ) {
        guard signIn.isCurrent else { return }
        var next = document
        edit(&next, document.stamp(at: now()))
        guard next != document else { return }
        save(next, for: signIn)
        Defaults[.clubSubscriptionsPushPending, for: signIn] = true
        onChange?()
    }

    private func save(_ next: ClubSubscriptionsDocument, for signIn: SignIn) {
        let hadSubscriptions = hasSubscriptions
        Defaults[.clubSubscriptions, for: signIn] = next.json()
        document = next
        if !hadSubscriptions, hasSubscriptions { onFirstSubscription?() }
    }
}
