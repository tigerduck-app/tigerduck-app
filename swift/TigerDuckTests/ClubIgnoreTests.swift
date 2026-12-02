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
            subscriptions: stores.subscriptions, directory: stores.directory
        )
    }

    private static func ignoredIDs(_ feed: ClubActivities) -> [Int] {
        feed.occurrences(on: week).filter(\.isIgnored).map(\.id)
    }

    @Test("an ignored activity is marked for this account, a store opened later still marks it, and undoing clears it")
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
            #expect(Defaults[.ignoredClubActivities, for: testSignIn].isEmpty)
        }
    }

    @Test("an ignored activity whose day has passed is dropped, and then from storage too")
    func pastDaysAreDropped() async throws {
        try await withExclusiveRealDefaults {
            let stores = try ClubMock.stores(dates: Self.week)
            defer { ClubMock.reset(stores) }
            let tomorrow = TaipeiTime.dayKey(for: AppClock.now().addingTimeInterval(86_400))
            Defaults[.ignoredClubActivities, for: testSignIn] = ["1": "2020-01-06", "2": tomorrow]

            let reopened = Self.reopened(stores)
            #expect(reopened.ignored == [2: tomorrow])

            reopened.dropPassedIgnores(for: testSignIn)
            #expect(Defaults[.ignoredClubActivities, for: testSignIn] == ["2": tomorrow])
        }
    }

    @Test("a store kept open drops an ignore whose day has passed, as a reopened one does")
    func passedDaysLeaveAnOpenStore() async throws {
        try await withExclusiveRealDefaults {
            let stores = try ClubMock.stores(dates: Self.week)
            defer { ClubMock.reset(stores) }
            let past = ClubOccurrence(
                id: 1, clubID: 1, clubName: "", color: 0, priority: 0, day: "2020-01-06",
                start: 600, end: 660, location: "", kind: .meeting, name: "", content: ""
            )
            stores.feed.setIgnored(true, past, for: testSignIn)
            #expect(stores.feed.ignored == [1: "2020-01-06"])

            stores.feed.dropPassedIgnores(for: testSignIn)

            #expect(stores.feed.ignored.isEmpty)
            #expect(Defaults[.ignoredClubActivities, for: testSignIn].isEmpty)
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
            Defaults[.ignoredClubActivities, for: testSignIn] = ["1": later]

            let reopened = Self.reopened(stores)

            #expect(Self.ignoredIDs(reopened).isEmpty)
            reopened.setIgnored(true, first, for: testSignIn)
            #expect(Self.ignoredIDs(reopened) == [1])
            #expect(Defaults[.ignoredClubActivities, for: testSignIn] == ["1": first.day])
        }
    }

    @Test("signing out of the school account forgets the ignored activities")
    func signOutForgets() async throws {
        try await withExclusiveRealDefaults {
            let seeded = ClubOccurrence(
                id: 1, clubID: 101, clubName: "Club", color: 0, priority: 0, day: "2099-01-05", start: 1140, end: 1260,
                location: "TR-412", kind: .meeting, name: "Meeting", content: ""
            )
            ClubActivities.shared.setIgnored(true, seeded, for: testSignIn)
            #expect(ClubActivities.shared.ignored == [1: "2099-01-05"])
            let root = FileManager.default.temporaryDirectory.appending(path: "ClubIgnore-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: root) }

            ClubActivities.forgetAccount(in: AccountStorage(folders: CacheFolders(root: root)))

            #expect(Defaults[.ignoredClubActivities, for: testSignIn].isEmpty)
            #expect(ClubActivities.shared.ignored.isEmpty)
            #expect(SignOutPlan.schoolStores.contains { ObjectIdentifier($0) == ObjectIdentifier(ClubActivities.self) })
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
