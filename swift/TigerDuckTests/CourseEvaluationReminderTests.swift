import Defaults
import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct CourseEvaluationReminderTests {
    private static let start = Date(timeIntervalSince1970: 1_700_000_000)

    private static func list(done: [Bool], term: CourseEvaluationTerm = .final) -> CourseEvaluationList {
        CourseEvaluationList(term: term, courses: done.enumerated().map { index, isDone in
            .init(courseNo: "CC99011\(index)", name: "", teacher: "", section: .general, isDone: isDone,
                  opening: isDone ? nil : .init(subKind: "0", givelessonteach: "T00\(index)"))
        }, token: "t")
    }

    private static func check(_ list: CourseEvaluationList?) -> CourseEvaluationCheck {
        CourseEvaluationCheck(list, readStartedAt: start)
    }

    @Test("a list with a course left shows the dot in either term; a list all done, an empty list and no list do not")
    func outcomes() {
        #expect(Self.check(Self.list(done: [true, false, false])).outcome == .pending(2))
        #expect(Self.check(Self.list(done: [false], term: .midterm)).showsDot)
        #expect(Self.check(Self.list(done: [true, true])).outcome == .allDone)
        #expect(Self.check(Self.list(done: [])).outcome == .noList)
        #expect(Self.check(nil).outcome == .noList)
        #expect(![Self.list(done: [true]), Self.list(done: []), nil].contains { Self.check($0).showsDot })
    }

    @Test("every course done holds for 3 days and no list for 1; courses left and a clock set back read again")
    func freshness() {
        let day: TimeInterval = 24 * 60 * 60
        let allDone = Self.check(Self.list(done: [true]))
        #expect(allDone.isFresh(now: Self.start.addingTimeInterval(3 * day - 1)))
        #expect(!allDone.isFresh(now: Self.start.addingTimeInterval(3 * day)))
        #expect(!allDone.isFresh(now: Self.start.addingTimeInterval(-60)))
        let noList = Self.check(nil)
        #expect(noList.isFresh(now: Self.start.addingTimeInterval(day - 1)))
        #expect(!noList.isFresh(now: Self.start.addingTimeInterval(day)))
        #expect(!Self.check(Self.list(done: [false])).isFresh(now: Self.start))
    }

    @Test("an automatic check waits out a fresh result and 30 minutes after any attempt, failed ones included")
    func due() {
        let pending = Self.check(Self.list(done: [false]))
        let halfHour = CourseEvaluationReminder.attemptPolicy.lifetime
        #expect(CourseEvaluationReminder.isDue(stored: nil, lastAttempt: nil, now: Self.start))
        #expect(!CourseEvaluationReminder.isDue(stored: Self.check(Self.list(done: [true])), lastAttempt: nil, now: Self.start))
        #expect(!CourseEvaluationReminder.isDue(stored: pending, lastAttempt: Self.start, now: Self.start.addingTimeInterval(halfHour - 1)))
        #expect(!CourseEvaluationReminder.isDue(stored: nil, lastAttempt: Self.start, now: Self.start.addingTimeInterval(60)))
        #expect(CourseEvaluationReminder.isDue(stored: pending, lastAttempt: Self.start, now: Self.start.addingTimeInterval(halfHour)))
        #expect(CourseEvaluationReminder.isDue(stored: pending, lastAttempt: Self.start, now: Self.start.addingTimeInterval(-60)))
    }

    @Test("a read that began before the stored one is dropped unless the stored one is ahead of the clock, the demo and an old sign-in record nothing, and the school sign-out forgets it")
    func recording() async {
        await withExclusiveRealDefaults {
            let saved = (Defaults[.courseEvaluationCheck], Defaults[.courseEvaluationCheckAttemptedAt])
            defer {
                Defaults[.courseEvaluationCheck, for: testSignIn] = saved.0
                Defaults[.courseEvaluationCheckAttemptedAt, for: testSignIn] = saved.1
            }
            CourseEvaluationReminder.forgetAccount()

            CourseEvaluationReminder.record(Self.list(done: [true]), readStartedAt: Self.start, for: testSignIn)
            CourseEvaluationReminder.record(Self.list(done: [false]), readStartedAt: Self.start.addingTimeInterval(-1), for: testSignIn)
            #expect(Defaults[.courseEvaluationCheck]?.outcome == .allDone)
            CourseEvaluationReminder.record(Self.list(done: [false]), readStartedAt: Self.start.addingTimeInterval(1), for: testSignIn)
            #expect(Defaults[.courseEvaluationCheck]?.outcome == .pending(1))

            let ahead = Self.start.addingTimeInterval(86_400)
            CourseEvaluationReminder.record(Self.list(done: [false, false]), readStartedAt: ahead, for: testSignIn, now: ahead)
            CourseEvaluationReminder.record(Self.list(done: [false]), readStartedAt: Self.start.addingTimeInterval(2), for: testSignIn, now: Self.start.addingTimeInterval(2))
            #expect(Defaults[.courseEvaluationCheck]?.outcome == .pending(1))

            let session = AccountSession()
            let old = session.currentSignIn
            _ = session.startDemoSignIn()
            CourseEvaluationReminder.record(nil, readStartedAt: Self.start.addingTimeInterval(2), for: old)
            CourseEvaluationReminder.record(nil, readStartedAt: Self.start.addingTimeInterval(2), for: session.currentSignIn)
            #expect(Defaults[.courseEvaluationCheck]?.outcome == .pending(1))

            Defaults[.courseEvaluationCheckAttemptedAt, for: testSignIn] = Self.start
            CourseEvaluationReminder.forgetAccount()
            #expect(Defaults[.courseEvaluationCheck] == nil)
            #expect(Defaults[.courseEvaluationCheckAttemptedAt] == nil)
        }
    }

    @Test("the entry page leads to the open list; another page there means none is open, and an error page says neither")
    func entryPage() throws {
        func openTerm(_ path: String, _ status: Int) throws -> CourseEvaluationTerm? {
            let url = try #require(URL(string: CourseEvaluationTerm.origin + path))
            return try CourseEvaluationSite.openTerm(
                at: try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
            )
        }
        #expect(try openTerm(CourseEvaluationTerm.final.listPath, 200) == .final)
        #expect(try openTerm("/JudgeCourseServ/", 200) == nil)
        for status in [403, 404] {
            #expect(throws: CourseEvaluationError.entryRefused) { try openTerm("/JudgeCourseServ/", status) }
        }
        #expect(throws: CourseEvaluationError.serverError) { try openTerm("/JudgeCourseServ/", 503) }
    }

    @Test("a refused entry page counts as no list, except against a dot whose list was read within the last day")
    func refusedEntry() async {
        await withExclusiveRealDefaults {
            let saved = Defaults[.courseEvaluationCheck]
            defer { Defaults[.courseEvaluationCheck, for: testSignIn] = saved }
            @MainActor func afterRefusal(of list: CourseEvaluationList?, hours: Double) -> CourseEvaluationCheck.Outcome? {
                let now = Self.start.addingTimeInterval(hours * 3600)
                Defaults[.courseEvaluationCheck, for: testSignIn] = list.map { CourseEvaluationCheck($0, readStartedAt: Self.start) }
                CourseEvaluationReminder.recordRefusal(readStartedAt: now, for: testSignIn, now: now)
                return Defaults[.courseEvaluationCheck]?.outcome
            }

            #expect(afterRefusal(of: Self.list(done: [false]), hours: 23) == .pending(1))
            #expect(afterRefusal(of: Self.list(done: [false]), hours: 24) == .noList)
            #expect(afterRefusal(of: Self.list(done: [true]), hours: 73) == .noList)
            #expect(afterRefusal(of: nil, hours: 0) == .noList)
        }
    }

    @Test("no check while the page is open, a post or a sign-in is under way, the password was refused, onboarding is unfinished or on the demo")
    func skips() async {
        await withExclusiveRealDefaults {
            let saved = (Defaults[.hasCompletedOnboarding], SchoolPasswordPosts.storedPasswordRefusals)
            defer {
                Defaults[.hasCompletedOnboarding] = saved.0
                SchoolPasswordPosts.setStoredPasswordRefusals(saved.1, for: testSignIn)
            }
            let auth = AuthService(keychainHasCredentials: { false }, notificationCenter: NotificationCenter())
            let may = { CourseEvaluationReminder.mayCheck(auth: auth, signIn: testSignIn) }
            Defaults[.hasCompletedOnboarding] = true
            SchoolPasswordPosts.setStoredPasswordRefusals((0, nil), for: testSignIn)
            #expect(may())

            CourseEvaluationReminder.screenAppeared()
            CourseEvaluationReminder.screenAppeared()
            CourseEvaluationReminder.screenDisappeared()
            #expect(!may())
            CourseEvaluationReminder.screenDisappeared()
            CourseEvaluationReminder.screenDisappeared()
            #expect(CourseEvaluationReminder.screensOpen == 0)

            let claimed = CourseEvaluationClaims.shared.claim(["CC9901100"])
            #expect(!may())
            CourseEvaluationClaims.shared.release(claimed)

            auth.isLoggingIn = true
            #expect(!may())
            auth.isLoggingIn = false

            SchoolPasswordPosts.setStoredPasswordRefusals((1, Self.start), for: testSignIn)
            #expect(!may())
            SchoolPasswordPosts.setStoredPasswordRefusals((0, nil), for: testSignIn)

            Defaults[.hasCompletedOnboarding] = false
            #expect(!may())
            Defaults[.hasCompletedOnboarding] = true

            let session = AccountSession()
            _ = session.startDemoSignIn()
            #expect(!CourseEvaluationReminder.mayCheck(auth: auth, signIn: session.currentSignIn))
            #expect(may())
        }
    }

    @Test("the dot goes on the evaluation's own tab when the tab bar has it, on More otherwise")
    func dotTab() {
        #expect(CourseEvaluationReminder.dotTab(in: [.home, .classTable]) == .more)
        #expect(CourseEvaluationReminder.dotTab(in: [.home, .courseEvaluation]) == .courseEvaluation)
    }
}
