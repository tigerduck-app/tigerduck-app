#if os(iOS)
import Defaults
import SwiftUI
import Testing
import TigerDuckCore
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct DemoScreensTests {
    static let looks = [UIUserInterfaceStyle.light, .dark].map { ClubScreensTests.Look(style: $0, textSize: .large) }

    private static func name(_ screen: String, _ look: ClubScreensTests.Look) -> String {
        "demo-\(screen)-\(look.testDescription)"
    }

    private static func course(changed kind: String) throws -> String {
        let fixture = try #require(DemoFixture.bundled)
        let change = try #require(fixture.courseChanges?.first { $0.kind == kind })
        return try #require(fixture.courses?.first { $0.courseNo == change.courseNo }).name.text(in: .en)
    }

    /// Run inside `withExclusiveRealDefaults`.
    @MainActor
    struct Clubs {
        let root = FileManager.default.temporaryDirectory.appending(path: "DemoClubScreens-\(UUID().uuidString)")
        let subscriptions = ClubSubscriptions()
        let directory: ClubDirectory
        let feed: ClubActivities

        init() {
            Defaults.reset(.clubSubscriptions, .clubSubscriptionsPushPending)
            let files = ClubFiles(folders: CacheFolders(root: root))
            directory = ClubDirectory(files: files, chinese: { false })
            feed = ClubActivities(files: files, subscriptions: subscriptions, directory: directory)
        }

        func write(_ account: DemoAccount) throws {
            var account = account
            account.stores.showClubs = { clubs, activities in
                directory.show(clubs)
                feed.show(activities)
            }
            let fixture = try #require(account.fixture)
            account.write(fixture, for: DemoAccountTests.demoSignIn())
            for club in fixture.clubs ?? [] where club.subscribed == true { subscriptions.subscribe(club.id, for: testSignIn) }
        }

        func remove() {
            Defaults.reset(.clubSubscriptions, .clubSubscriptionsPushPending)
            try? FileManager.default.removeItem(at: root)
        }
    }

    @Test("the demo's class table underlines the coming quiz and shows the online class and the clubs", arguments: looks)
    func classTable(look: ClubScreensTests.Look) async throws {
        try await withExclusiveRealDefaults {
            try await withAccessibilityAutomation {
                let signIn = testSignIn
                let saved = (
                    Defaults[.classTableSelectedSemester, for: signIn], Defaults[.courseChanges], HeldScheduleDisplay()
                )
                let clubs = Clubs()
                defer {
                    Defaults[.classTableSelectedSemester, for: signIn] = saved.0
                    Defaults[.courseChanges, for: testSignIn] = saved.1
                    saved.2.restore()
                    clubs.remove()
                }
                let folder = DemoAccountTests.Folder()
                try clubs.write(DemoAccountTests.account(folder, courseChanges: { feed, _ in Defaults[.courseChanges, for: testSignIn] = feed }))
                let model = ClassTableViewModel(
                    courses: folder.cache.courses, importedTables: folder.classmates, clubs: clubs.feed
                )
                let term = SchoolTerms.ofClasses
                saved.2.set(.room, true)
                SchoolAccountKeys.pickSemester(term, for: signIn)
                model.pickSemester(term, for: signIn)
                model.reloadFromCache()
                model.grid.showClubs(on: (1...7).map { ClassTableViewModel.nextDate(onWeekday: $0, from: AppClock.now()) })
                #expect(model.showsThisWeek)
                #expect(Set(model.grid.clubs.values.joined().map(\.clubID)) == Set(DemoAccountTests.subscribedClubs))

                let table = VStack { TimetableGridView(viewModel: model); Spacer(minLength: 0) }
                    .padding(.top, 60)
                    .environment(AppPreferences())
                let window = try ClubScreensTests.show(table, look: look, height: 1100)
                defer { window.isHidden = true }
                let quiz = "\(try Self.course(changed: "assessment")), \(String(localized: "course_change_assessment"))"
                let kali = try #require(model.grid.clubs.values.joined().first { $0.clubID == 93 })
                try await waitUntil {
                    exposedAccessibilityLabels(in: window).contains { $0.contains(quiz) }
                        && accessibilityElement(labeled: TimetableClubBlock.spoken(kali), in: window) != nil
                }
                try await Task.sleep(for: .milliseconds(400))
                window.saveSnapshot(as: Self.name("class-table", look))

                let labels = exposedAccessibilityLabels(in: window)
                let online = "\(try Self.course(changed: "online")), \(String(localized: "course_change_online"))"
                #expect(labels.contains { $0.contains(online) })
            }
        }
    }

    @Test("the demo's clubs fill the subscribe sheet, its own first", arguments: looks)
    func clubs(look: ClubScreensTests.Look) async throws {
        try await withExclusiveRealDefaults {
            try await withAccessibilityAutomation {
                let clubs = Clubs()
                defer { clubs.remove() }
                try clubs.write(DemoAccountTests.account(DemoAccountTests.Folder()))

                let sheet = ClubSubscribeSheet(signIn: testSignIn, directory: clubs.directory, subscriptions: clubs.subscriptions)
                let window = try ClubScreensTests.show(sheet, look: look, height: 900)
                defer { window.isHidden = true }
                try await waitUntil { ClubScreensTests.shows("Cyber Security Research Club", in: window) }
                try await Task.sleep(for: .milliseconds(400))
                window.saveSnapshot(as: Self.name("clubs", look))

                #expect(clubs.subscriptions.subscribedIDs == DemoAccountTests.subscribedClubs)
            }
        }
    }

    @Test("the demo's transcript fills the score screen", arguments: looks)
    func scores(look: ClubScreensTests.Look) async throws {
        try await withAccessibilityAutomation {
            let folder = DemoAccountTests.Folder()
            let account = DemoAccountTests.account(folder)
            let fixture = try #require(account.fixture)
            account.write(fixture, for: DemoAccountTests.demoSignIn())
            let files = ScoreReportFiles(folders: folder.cache.folders)
            let shown = ScoreViewModel(
                reports: ScoreReports(stored: { NTUSTScoreService.cachedScoreReport(studentId: $0, files: files) })
            )
            shown.showCachedReport(for: DemoAccountTests.studentId)

            let screen = ScrollView {
                VStack(spacing: TigerDuckTheme.Spacing.lg) {
                    ScoreTranscript(viewModel: shown, policy: VisualStylePolicy(preset: .default)) { _ in }
                }
                .padding(.vertical, TigerDuckTheme.Spacing.md)
            }
            .background(Color.backgroundPrimary)
            let window = try ClubScreensTests.show(screen, look: look, height: 1400)
            defer { window.isHidden = true }
            let newest = try #require(fixture.scores?.terms?.first { $0.termsAgo == 0 }?.courses?.first).name.text(in: .en)
            try await waitUntil { exposedAccessibilityTexts(in: window).contains { $0.contains(newest) } }
            try await Task.sleep(for: .milliseconds(400))
            window.saveSnapshot(as: Self.name("scores", look))

            #expect(!ClubScreensTests.shows(try #require(fixture.scores?.student).text(in: .en), in: window))
        }
    }

    /// 09:00 in Taipei on the day the run starts, read once, so that the dates written and the day the
    /// screen shows agree across a midnight while the pictures still show the run's week.
    private static let day = TaipeiTime.calendar.startOfDay(for: AppClock.now()).addingTimeInterval(9 * 3600)

    private static func unfinished(dueOn day: Date? = nil) throws -> [DemoFixture.Assignment] {
        let fixture = try #require(DemoFixture.load(from: .main, today: Self.day))
        return (fixture.assignments ?? [])
            .filter { $0.completed != true && (day == nil || $0.due.hasPrefix(TaipeiTime.dayKey(for: Self.day))) }
            .sorted { $0.due < $1.due }
    }

    private static func written(_ folder: DemoAccountTests.Folder, for signIn: SignIn) throws -> DemoAccount {
        var account = DemoAccountTests.account(folder)
        account.now = { day }
        account.write(try #require(DemoFixture.load(from: .main, today: day)), for: signIn)
        return account
    }

    @Test("the demo's home lists today's classes and the assignments due in the coming days", arguments: looks)
    func home(look: ClubScreensTests.Look) async throws {
        try await withAccessibilityAutomation {
            let folder = DemoAccountTests.Folder()
            _ = try Self.written(folder, for: DemoAccountTests.demoSignIn())
            let courses = CanonicalCourseProvider(courses: folder.cache.courses).currentCourses()
            let due = folder.cache.assignments.loadAssignments().ofTimetable(courses).upcomingSorted()
            let unfinished = try Self.unfinished()
            #expect(due.map(\.dueDate) == unfinished.map { DemoTime.date($0.due) })

            let screen = ScrollView {
                VStack(spacing: TigerDuckTheme.Spacing.lg) {
                    TodayCourseCarousel(
                        courses: courses.coursesForToday(), hasAssignment: { no in due.contains { $0.courseNo == no } }
                    )
                    UpcomingAssignmentsView(assignments: due, policy: VisualStylePolicy(preset: .default), courses: courses)
                }
                .padding(.vertical, TigerDuckTheme.Spacing.md)
            }
            .background(Color.backgroundPrimary)
            .environment(AppPreferences())
            let window = try ClubScreensTests.show(screen, look: look, height: 1000)
            defer { window.isHidden = true }
            let title = try #require(due.first).title
            try await waitUntil { exposedAccessibilityTexts(in: window).contains { $0.contains(title) } }
            try await Task.sleep(for: .milliseconds(400))
            window.saveSnapshot(as: Self.name("home", look))
        }
    }

    @Test("the demo's calendar shows this month with today's deadline", arguments: looks)
    func calendar(look: ClubScreensTests.Look) async throws {
        try await withAccessibilityAutomation {
            let folder = DemoAccountTests.Folder()
            let signIn = DemoAccountTests.demoSignIn()
            let context = try Self.written(folder, for: signIn).stores.moodle(DemoAccountTests.studentId, signIn)
            let model = CalendarViewModel(assignments: folder.cache.assignments, courses: folder.cache.courses)
            model.load { context }
            model.selectedDate = Self.day
            model.displayedMonth = Self.day
            let today = model.eventsForSelectedDate
            let due = try Self.unfinished(dueOn: Self.day).map { $0.title.text(in: .en) }
            #expect(!due.isEmpty && today.map(\.title) == due)

            let screen = ScrollView {
                VStack(spacing: TigerDuckTheme.Spacing.lg) {
                    MonthCalendarView(viewModel: model)
                    Divider()
                    DayEventListView(date: model.selectedDate, events: today, assignment: model.assignment(for:))
                }
            }
            .background(Color.backgroundPrimary)
            .environment(AppPreferences())
            let window = try ClubScreensTests.show(screen, look: look, height: 1000)
            defer { window.isHidden = true }
            try await waitUntil { ClubScreensTests.shows(model.displayedMonth.spokenMonth, in: window) }
            try await Task.sleep(for: .milliseconds(400))
            window.saveSnapshot(as: Self.name("calendar", look))
        }
    }

    @Test("a demo course lists its staff, auditor and students", arguments: looks)
    func members(look: ClubScreensTests.Look) async throws {
        try await withAccessibilityAutomation {
            let folder = DemoAccountTests.Folder()
            let fixture = try #require(DemoFixture.bundled?.moodle)
            let moodle = fixture.courses(in: .en)
            let course = try #require(moodle.courses.first { $0.members.contains { $0.roles.contains { $0.shortName == "auditor_student" } } })
            let staff = course.members.filter { $0.roles.contains { $0.shortName.hasSuffix("teacher") || $0.shortName == "auditor_student" } }
            let store = MoodleCourseStore(
                courseId: course.moodleId, termCourseIds: [course.moodleId],
                context: MoodleCacheContext(
                    account: DemoAccountTests.studentId, cache: folder.cache.moodle, signIn: DemoAccountTests.demoSignIn()
                ),
                api: moodle.api()
            )
            await store.refreshMembers()
            #expect(store.members.value?.members.count == course.members.count)

            let list = NavigationStack {
                MoodleMembersView(store: store, policy: VisualStylePolicy(preset: .default)) { _ in }
            }
            let window = try ClubScreensTests.show(list, look: look, height: 1600)
            defer { window.isHidden = true }
            try await waitUntil { staff.allSatisfy { ClubScreensTests.shows($0.name, in: window) } }
            try await Task.sleep(for: .milliseconds(400))
            window.saveSnapshot(as: Self.name("members", look))
        }
    }
}
#endif
