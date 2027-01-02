#if os(iOS)
import Defaults
import SwiftUI
import Testing
import TigerDuckCore
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct DemoPenPalScreenTests {
    private static func name(_ screen: String, _ look: ClubScreensTests.Look) -> String {
        "demo-pen-pal-\(screen)-\(look.testDescription)-\(DemoLanguage.shown.rawValue)"
    }

    @Test("a demo pen pal is listed, draws their class table with the club they share, and their assignment opens as text", arguments: DemoScreensTests.looks)
    func penPal(look: ClubScreensTests.Look) async throws {
        try await withExclusiveRealDefaults {
            try await withAccessibilityAutomation {
                let signIn = testSignIn
                let saved = (
                    Defaults[.classTableSelectedSemester, for: signIn], HeldScheduleDisplay(), Defaults[.ssoLoginTimestamp]
                )
                let clubs = DemoScreensTests.Clubs()
                let fixture = try #require(DemoFixture.bundled?.penPals?.first)
                defer {
                    Defaults[.classTableSelectedSemester, for: signIn] = saved.0
                    saved.1.restore()
                    Defaults[.ssoLoginTimestamp, for: signIn] = saved.2
                    clubs.remove()
                    PenPalRefresh.shared.show([], of: fixture.id)
                }
                let folder = DemoAccountTests.Folder()
                let language = DemoLanguage.shown
                var account = DemoAccountTests.account(folder)
                account.language = { language }
                account.stores.showPenPalAssignments = { PenPalRefresh.shared.show($0, of: $1) }
                try clubs.write(account)
                account.enter(for: account.startSignIn(in: AccountSession(signIns: SignInSeries())))

                let model = ClassTableViewModel(courses: folder.cache.courses, importedTables: folder.classmates, clubs: clubs.feed)
                let term = SchoolTerms.byDate
                saved.1.set(.room, true)
                SchoolAccountKeys.pickSemester(term, for: signIn)
                model.pickSemester(term, for: signIn)
                folder.classmates.show(fixture.id)
                model.showShownTable()
                model.refreshClubs()
                let penPal = try #require(model.shownPerson)
                #expect(penPal.nickname == fixture.nickname?.text(in: language))
                #expect(Set(model.grid.clubs.values.joined().map(\.clubID)) == Set((fixture.clubs ?? []).map(\.id)))
                let due = try #require(fixture.assignments)
                #expect(due.allSatisfy { model.hasAssignment(for: $0.courseNo) })

                let credits = String(format: String(localized: "class_table_total_credits_value"), model.grid.totalCredits.creditsText)
                let table = VStack(alignment: .trailing) {
                    ClassTableOwnerLabel(owner: penPal.nickname, credits: credits, isPaused: penPal.isPausedPenPal(ownSyncOff: false))
                        .padding(.horizontal)
                    TimetableGridView(viewModel: model)
                    Spacer(minLength: 0)
                }
                .padding(.top, 60)
                .environment(AppPreferences())
                let course = try #require(fixture.courses?.first?.name.text(in: language))
                let drawn = try ClubScreensTests.show(table, look: look, height: 1100)
                try await waitUntil { exposedAccessibilityLabels(in: drawn).contains { $0.contains(course) } }
                try await Task.sleep(for: .milliseconds(400))
                drawn.saveSnapshot(as: Self.name("class-table", look))
                drawn.isHidden = true

                let listed = try #require(model.assignmentsFor(courseNo: due[0].courseNo, in: term).first)
                let assignment = try #require(model.people.sharedAssignment(listed))
                let page = try ClubScreensTests.show(NavigationStack { SharedAssignmentView(opened: assignment) }, look: look)
                try await waitUntil { ClubScreensTests.shows(assignment.title, in: page) }
                #expect(assignment.title == due[0].title.text(in: language))
                page.saveSnapshot(as: Self.name("assignment", look))
                page.isHidden = true

                let list = NavigationStack {
                    ClassTableListView(
                        store: folder.classmates, userName: DemoAccountTests.studentId, preferences: PenPalPreferences(list: folder.classmates)
                    )
                }
                let people = try ClubScreensTests.show(list, look: look, height: 874)
                defer { people.isHidden = true }
                try await waitUntil { ClubScreensTests.shows(penPal.nickname, in: people) }
                people.saveSnapshot(as: Self.name("list", look))
            }
        }
    }
}
#endif
