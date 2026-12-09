#if os(iOS)
import Defaults
import Foundation
import Testing
import TigerDuckCore
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct ClubIgnoreTests {
    private static let week = (1...7).map { ClassTableViewModel.nextDate(onWeekday: $0, from: AppClock.now()) }

    private static func reopened(_ stores: ClubMock.Stores) -> ClubActivities {
        ClubActivities(
            files: ClubFiles(folders: CacheFolders(root: stores.root)),
            subscriptions: ClubSubscriptions(), directory: stores.directory
        )
    }

    private static func ignoring(_ days: [Int: String]) -> ClubSubscriptionsDocument {
        var document = ClubSubscriptionsDocument()
        for (id, day) in days {
            document.ignored[id] = .init(value: .init(isIgnored: true, day: day), at: ClubSubscriptionsDocumentTests.at(0))
        }
        return document
    }

    private static func ignoredIDs(_ feed: ClubActivities) -> [Int] {
        feed.occurrences(on: week).filter(\.isIgnored).map(\.id)
    }

    @Test("an ignored activity is marked for this account, a store opened later still marks it, and undoing keeps an entry that says so")
    func ignoreIsKept() async throws {
        try await withExclusiveRealDefaults {
            let stores = try ClubMock.stores(dates: Self.week)
            defer { ClubMock.reset(stores) }
            let first = try #require(stores.feed.occurrences(on: Self.week).first { $0.id == 1 })

            stores.feed.setIgnored(true, first, for: testSignIn)

            #expect(Self.ignoredIDs(stores.feed) == [1])
            #expect(Self.ignoredIDs(Self.reopened(stores)) == [1])

            stores.feed.setIgnored(false, first, for: testSignIn)

            #expect(Self.ignoredIDs(stores.feed).isEmpty)
            #expect(Self.ignoredIDs(Self.reopened(stores)).isEmpty)
            #expect(ClubSubscriptions().document.ignored[1]?.value == .init(isIgnored: false, day: first.day))
            #expect(Defaults[.clubSubscriptionsPushPending])
        }
    }

    @Test("an ignored activity whose day has passed is not marked, and is dropped from storage once it has expired")
    func pastDaysAreDropped() async throws {
        try await withExclusiveRealDefaults {
            let stores = try ClubMock.stores(dates: Self.week)
            defer { ClubMock.reset(stores) }
            let tomorrow = TaipeiTime.dayKey(for: AppClock.now().addingTimeInterval(86_400))
            let yesterday = TaipeiTime.dayKey(for: AppClock.now().addingTimeInterval(-86_400))
            stores.subscriptions.merge(Self.ignoring([1: "2020-01-06", 2: tomorrow, 3: yesterday]), for: testSignIn)

            #expect(ClubSubscriptions().ignoredActivities == [2: tomorrow])

            stores.subscriptions.dropExpiredIgnores(for: testSignIn)
            #expect(ClubSubscriptions().document.ignored.mapValues(\.value.day) == [2: tomorrow, 3: yesterday])
        }
    }

    @Test("a store kept open no longer marks an activity whose day has passed, as a reopened one does not")
    func passedDaysLeaveAnOpenStore() async throws {
        try await withExclusiveRealDefaults {
            let pastWeek = Self.week.map { $0.addingTimeInterval(-28 * 86_400) }
            let stores = try ClubMock.stores(dates: pastWeek)
            defer { ClubMock.reset(stores) }
            let past = try #require(stores.feed.occurrences(on: pastWeek).first { $0.id == 1 })

            stores.feed.setIgnored(true, past, for: testSignIn)

            #expect(stores.subscriptions.document.ignored[1]?.value.day == past.day)
            #expect(stores.feed.occurrences(on: pastWeek).filter(\.isIgnored).isEmpty)
            #expect(Self.reopened(stores).occurrences(on: pastWeek).filter(\.isIgnored).isEmpty)
        }
    }

    @Test("an ignore holds for its activity on its own day only")
    func ignoreHoldsForItsDay() async throws {
        try await withExclusiveRealDefaults {
            let stores = try ClubMock.stores(dates: Self.week)
            defer { ClubMock.reset(stores) }
            let first = try #require(stores.feed.occurrences(on: Self.week).first { $0.id == 1 })
            let later = TaipeiTime.dayKey(for: AppClock.now().addingTimeInterval(40 * 86_400))
            #expect(first.day != later)
            stores.subscriptions.merge(Self.ignoring([1: later]), for: testSignIn)

            let reopened = Self.reopened(stores)

            #expect(Self.ignoredIDs(reopened).isEmpty)
            reopened.setIgnored(true, first, for: testSignIn)
            #expect(Self.ignoredIDs(reopened) == [1])
            #expect(ClubSubscriptions().document.ignored[1]?.value == .init(isIgnored: true, day: first.day))
        }
    }

    @Test("signing out of the school account forgets the ignored activities")
    func signOutForgets() async throws {
        try await withExclusiveRealDefaults {
            defer { Defaults.reset(.clubSubscriptions, .clubSubscriptionsPushPending) }
            ClubSubscriptions.shared.setIgnored(true, activity: 1, day: "2099-01-05", for: testSignIn)
            #expect(ClubSubscriptions.shared.ignoredActivities == [1: "2099-01-05"])
            let root = FileManager.default.temporaryDirectory.appending(path: "ClubIgnore-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: root) }

            ClubSubscriptions.forgetAccount(in: AccountStorage(folders: CacheFolders(root: root)))

            #expect(Defaults[.clubSubscriptions] == nil)
            #expect(ClubSubscriptions.shared.ignoredActivities.isEmpty)
            #expect(SignOutPlan.schoolStores.contains { ObjectIdentifier($0) == ObjectIdentifier(ClubSubscriptions.self) })
        }
    }

    @Test("a club block's menu: color and ignore, then Unsubscribe in red; each acts on that activity and club")
    func blockMenu() async throws {
        try await withExclusiveRealDefaults {
            let stores = try ClubMock.stores(dates: Self.week)
            defer { ClubMock.reset(stores) }
            let model = ClassTableViewModel(clubs: stores.feed)
            let club = try #require(stores.feed.occurrences(on: Self.week).first { $0.id == 1 })
            let menu = TimetableClubBlock.menu(club, viewModel: model, signIn: testSignIn)

            #expect(menu.map { $0.rows.map(\.title) } == [
                [String(localized: "class_table_club_color_picker_title"), String(localized: "class_table_club_ignore_activity")],
                [String(localized: "class_table_club_unsubscribe_action")],
            ])
            #expect(menu.flatMap(\.rows).map(\.isDestructive) == [false, false, true])

            menu[0].rows[1].perform()
            let ignored = try #require(stores.feed.occurrences(on: Self.week).first { $0.id == 1 })
            #expect(ignored.isIgnored)
            #expect(TimetableClubBlock.menu(ignored, viewModel: model, signIn: testSignIn)[0].rows[1].title
                == String(localized: "class_table_club_ignore_activity_undo"))
            #expect(TimetableClubBlock.spoken(ignored)
                .hasPrefix("\(ignored.clubName), \(String(localized: "a11y_class_table_club_ignored")), "))
            #expect(ConflictPickerSheet.Row(club: ignored).spokenDetails?.first == String(localized: "a11y_class_table_club_ignored"))

            menu[1].rows[0].perform()
            #expect(!stores.subscriptions.subscribedIDs.contains(club.clubID))
            #expect(!stores.feed.occurrences(on: Self.week).contains { $0.clubID == club.clubID })
        }
    }
}
#endif
