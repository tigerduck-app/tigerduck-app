import Defaults
import Foundation
import Observation
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct PenPalsOwnSyncOffTests {
    private final class Flag: @unchecked Sendable {
        var raised = false
    }

    @Test("with the device's TigerSync off the store draws no pen pal, goes back to the student's own class table and rotates past them while the list still names them as paused, and turning it on draws them again")
    func theStore() throws {
        let suiteName = "PenPalsOwnSyncOffTests.\(UUID().uuidString)"
        let suite = try #require(UserDefaults(suiteName: suiteName))
        let root = FileManager.default.temporaryDirectory.appending(path: suiteName)
        defer {
            suite.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: root)
        }
        let key = AccountKey<Bool>("cloudSyncEnabled", default: true, suite: suite)
        let store = ImportedClassTableStore(
            fileURL: root.appending(path: "imported.json"), signedInStudentId: { "B11300000" }, ownSync: CloudSyncPreference(key: key)
        )
        func term(_ courseNo: String) -> [ImportedPerson.Term] {
            [ImportedPerson.Term(semester: SchoolTerms.ofClasses, courseNos: [courseNo], courses: [])]
        }
        let allows = PenPalAPI.Allows(latestClassTable: true, clubs: true, assignments: true)
        let record = ImportedPerson.PenPal(name: nil, pairedAt: Date(), allowsMe: allows, iAllow: allows)
        let penPal = ImportedPerson(id: UUID(), studentId: "B11300009", nickname: "Pal", importedAt: Date(), sharedAt: nil, terms: term("CS1010001"), penPal: record)
        let copy = ImportedPerson(id: UUID(), studentId: "B11300010", nickname: "Copy", importedAt: Date(), sharedAt: nil, terms: term("MA1010002"))
        store.update(for: testSignIn) { $0 = [penPal, copy] }
        store.show(penPal.id)
        #expect(store.shownPersonID == penPal.id)
        #expect(!store.listsPenPalsAsPaused)
        #expect(store.takesShareCode(penPal))
        #expect(!penPal.isPausedPenPal(ownSyncOff: false))
        let revision = store.revision
        let redrawn = Flag()
        withObservationTracking { _ = store.shownTable } onChange: { redrawn.raised = true }

        Defaults[key, for: testSignIn] = false

        #expect(redrawn.raised)
        #expect(store.revision != revision)
        #expect(store.people.map(\.id) == [penPal.id, copy.id])
        #expect(store.drawn.map(\.id) == [copy.id])
        #expect(store.shownPersonID == nil)
        #expect(store.shownTable.personID == nil)
        #expect(store.listsPenPalsAsPaused)
        #expect(!store.takesShareCode(penPal))
        #expect(penPal.isPausedPenPal(ownSyncOff: true))
        #expect(!copy.isPausedPenPal(ownSyncOff: true))
        let listed = ClassTableSwitcherEntry.sections(in: store, userName: "B11300000").joined().map(\.id)
        #expect(!listed.contains(ClassTableSwitcherEntry.person(id: penPal.id, nickname: "Pal", isShown: false).id))
        #expect(listed.contains(ClassTableSwitcherEntry.person(id: copy.id, nickname: "Copy", isShown: false).id))
        let courses = CourseStore(folders: CacheFolders(root: root))
        #expect(CourseChangeList.current(courses: courses, imported: store).courses == ["MA1010002"])

        Defaults[key, for: testSignIn] = true
        #expect(store.shownPersonID == nil)
        #expect(CourseChangeList.current(courses: courses, imported: store).courses == ["CS1010001", "MA1010002"])
        store.show(copy.id)
        store.show(penPal.id)

        Defaults[key, for: testSignIn] = false
        store.showPrevious()
        #expect(store.shownPersonID == copy.id)
        store.show(nil)
        store.show(penPal.id)
        #expect(store.shownPersonID == nil)
        store.showNext()
        #expect(store.shownPersonID == copy.id)
        store.showNext()
        #expect(store.shownPersonID == nil)
        store.showPrevious()
        #expect(store.shownPersonID == copy.id)
    }

    @Test("a pen pal's own page shows nothing of theirs while the device's TigerSync is off")
    func thePersonPage() async throws {
        let suiteName = "PenPalsOwnSyncOffTests.\(UUID().uuidString)"
        let suite = try #require(UserDefaults(suiteName: suiteName))
        let root = FileManager.default.temporaryDirectory.appending(path: suiteName)
        let key = AccountKey<Bool>("cloudSyncEnabled", default: true, suite: suite)
        let store = ImportedClassTableStore(
            fileURL: root.appending(path: "imported.json"), signedInStudentId: { "B11300000" }, ownSync: CloudSyncPreference(key: key)
        )
        let allows = PenPalAPI.Allows(latestClassTable: true, clubs: true, assignments: true)
        var record = ImportedPerson.PenPal(name: nil, pairedAt: Date(), allowsMe: allows, iAllow: allows)
        record.listed = PenPalAPI.Versions(classTable: "1", clubs: "1", assignments: "1")
        let penPal = ImportedPerson(id: UUID(), studentId: "B11300009", nickname: "Pal", importedAt: Date(), sharedAt: nil, terms: [], penPal: record)
        store.update(for: testSignIn) { $0 = [penPal] }
        PenPalRefresh.shared.show([], of: penPal.id)
        defer {
            suite.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: root)
        }
        try await withAccessibilityAutomation {
            let window = try ClubScreensTests.show(NavigationStack { PenPalPage(store: store, id: penPal.id) }, look: ClubScreensTests.looks[0])
            defer { window.isHidden = true }
            let theirs = [String(localized: "pen_pal_show_class_table"), String(localized: "pen_pal_assignments_empty")]
            @MainActor func shows(_ text: String) -> Bool { shownListLabels(in: window).contains { $0.contains(text) } }
            try await waitUntil { theirs.allSatisfy(shows) }

            Defaults[key, for: testSignIn] = false
            try await waitUntil { !theirs.contains(where: shows) }
            #expect(shows("B11300009"))
        }
    }

    @Test("the demo account's pen pal is drawn although its TigerSync is off")
    func theDemoAccount() throws {
        let suiteName = "PenPalsOwnSyncOffTests.\(UUID().uuidString)"
        let suite = try #require(UserDefaults(suiteName: suiteName))
        let root = FileManager.default.temporaryDirectory.appending(path: suiteName)
        defer {
            suite.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: root)
        }
        let key = AccountKey<Bool>("cloudSyncEnabled", default: false, suite: suite)
        let store = ImportedClassTableStore(
            fileURL: root.appending(path: "imported.json"), signedInStudentId: { "B11308964" },
            ownSync: CloudSyncPreference(key: key, isDemo: { true })
        )
        let allows = PenPalAPI.Allows(latestClassTable: true, clubs: true, assignments: true)
        let record = ImportedPerson.PenPal(name: nil, pairedAt: Date(), allowsMe: allows, iAllow: allows)
        let penPal = ImportedPerson(id: UUID(), studentId: "B11308966", nickname: "Pal", importedAt: Date(), sharedAt: nil, terms: [], penPal: record)
        store.update(for: testSignIn) { $0 = [penPal] }

        #expect(!store.listsPenPalsAsPaused)
        #expect(store.drawn.map(\.id) == [penPal.id])
    }

    @Test("above a paused pen pal's class table the paused mark takes the credits' place, and any other shows the credits", arguments: ClubScreensTests.looks)
    func theOwnerLabel(look: ClubScreensTests.Look) async throws {
        try await withAccessibilityAutomation {
            let labels = VStack(alignment: .trailing, spacing: 12) {
                ClassTableOwnerLabel(owner: "怡君", credits: "18 credits", isPaused: true)
                ClassTableOwnerLabel(owner: "Ming", credits: "18 credits")
                ClassTableOwnerLabel(owner: "Live", credits: "20 credits")
                ClassTableOwnerLabel(owner: nil, credits: "16 credits")
            }
            let window = try ClubScreensTests.show(labels, look: look)
            defer { window.isHidden = true }

            for spoken in ["怡君 · \(String(localized: "a11y_pen_pal_paused"))", "Ming · 18 credits", "Live · 20 credits", "16 credits"] {
                try await waitUntil { accessibilityElement(labeled: spoken, in: window) != nil }
            }
            window.saveSnapshot(as: "owner-label-\(look.testDescription)-\(UIDevice.current.systemVersion)")
        }
    }

    @Test("a pen pal who shares only their clubs gets an empty room as tall as the term picker, and no credits")
    func noTermToPick() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "PenPalsOwnSyncOffTests.\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ImportedClassTableStore(fileURL: root.appending(path: "imported.json"), signedInStudentId: { "B11300000" })
        let allows = PenPalAPI.Allows(latestClassTable: false, clubs: true, assignments: false)
        let record = ImportedPerson.PenPal(name: nil, pairedAt: Date(), allowsMe: allows, iAllow: allows)
        let penPal = ImportedPerson(id: UUID(), studentId: "B11300009", nickname: "Pal", importedAt: Date(), sharedAt: nil, terms: [], penPal: record)
        store.update(for: testSignIn) { $0 = [penPal] }
        let model = ClassTableViewModel(courses: CourseStore(folders: CacheFolders(root: root)), importedTables: store)
        func height() -> CGFloat {
            UIHostingController(rootView: ClassTableTermPicker(viewModel: model) { _ in })
                .sizeThatFits(in: CGSize(width: 200, height: CGFloat.greatestFiniteMagnitude)).height
        }
        let own = height()

        store.show(penPal.id)
        model.showShownTable()

        #expect(model.availableSemesters.isEmpty)
        #expect(own > 20 && height() == own)
        #expect(ClassTableOwnerLabel(owner: "Pal", credits: nil).spoken == "Pal")
    }

    private static func asking(hasPenPals: Bool = true, isLast: Bool? = true) -> SyncOffQuestion {
        SyncOffQuestion(hasPenPals: { hasPenPals }, isLastSharingDevice: { _ in isLast })
    }

    private static func question(
        _ on: Binding<Bool>, _ which: SyncSwitch = .tigerSync, hasPenPals: Bool = true, for signIn: SignIn = testSignIn
    ) async -> SyncOffQuestion {
        let question = asking(hasPenPals: hasPenPals)
        question.binding(which, on, for: signIn).wrappedValue = false
        await question.reading?.value
        return question
    }

    @Test("without a pen pal or a feature that stops a switch goes off at once, turning one on is never asked about, the question names the switch that was turned, and only that switch of that account shows off while the answer is read")
    func nothingToAsk() async {
        var on = true
        let plain = Binding(get: { on }, set: { on = $0 })

        let none = await Self.question(plain, hasPenPals: false)
        #expect(!on)
        #expect(none.asked == nil)

        let some = Self.asking()
        some.binding(.courses, plain, for: testSignIn).wrappedValue = true
        #expect(on)
        #expect(some.asked == nil)
        some.binding(.assignments, plain, for: testSignIn).wrappedValue = false
        #expect(!on)
        #expect(some.asked == nil && some.reading == nil)
        on = true

        let courses = some.binding(.courses, plain, for: testSignIn)
        courses.wrappedValue = false
        #expect(!some.isSending)
        #expect(on)
        #expect(!courses.wrappedValue)
        #expect(some.binding(.tigerSync, plain, for: testSignIn).wrappedValue)
        #expect(some.binding(.courses, plain, for: TestSignIn().signIn).wrappedValue)
        some.binding(.tigerSync, plain, for: testSignIn).wrappedValue = false
        await some.reading?.value
        #expect(courses.wrappedValue)
        #expect(some.asked?.pausing == .courses)
        #expect(some.asked.map { String(localized: $0.nameKey) } == String(localized: "cloud_sync_class_table"))
    }

    @Test("a feature that stops is named before the switch goes off, together with the pen pals only where this device is the last to share")
    func namesWhatStops() async throws {
        var on = true
        let plain = Binding(get: { on }, set: { on = $0 })
        func ask(_ which: SyncSwitch, hasPenPals: Bool, isLast: Bool = true, _ stops: [String]) async -> SyncOffQuestion.Asked? {
            let question = Self.asking(hasPenPals: hasPenPals, isLast: isLast)
            question.binding(which, plain, for: testSignIn, stopping: stops).wrappedValue = false
            await question.reading?.value
            return question.asked
        }
        let both = String(format: String(localized: "sync_off_stops_two"), "A", "B")
        let penPals = String(localized: "sync_off_pen_pals_message")

        let alone = try #require(await ask(.courses, hasPenPals: false, ["A", "B"]))
        #expect(alone.message == both && alone.pausing == nil)
        let oneStops = try #require(await ask(.assignments, hasPenPals: true, ["A"]))
        #expect(oneStops.message == String(format: String(localized: "sync_off_stops_one"), "A") && oneStops.pausing == nil)
        let shared = try #require(await ask(.tigerSync, hasPenPals: true, isLast: false, ["A", "B"]))
        #expect(shared.message == both && shared.pausing == nil)
        let last = try #require(await ask(.tigerSync, hasPenPals: true, ["A", "B"]))
        #expect(last.message == both + "\n" + penPals && last.pausing == .tigerSync)
        #expect(on)

        let sender = Self.asking(hasPenPals: false)
        #expect(sender.turnOff(alone) { _, _ in Issue.record("asked the backend with no pen pal to pause") } == nil)
        #expect(!on)
    }

    @Test("a device that is not the last to share turns a switch off without a question, and the last one, or one the backend did not answer, asks", arguments: [SyncSwitch.tigerSync, .courses])
    func onlyTheLastDeviceAsks(which: SyncSwitch) async {
        for (isLast, asks) in [(false, false), (true, true), (nil, true)] as [(Bool?, Bool)] {
            var on = true
            let question = Self.asking(isLast: isLast)
            question.binding(which, Binding(get: { on }, set: { on = $0 }), for: testSignIn).wrappedValue = false
            await question.reading?.value

            #expect((question.asked != nil) == asks, "\(String(describing: isLast))")
            #expect(on == asks, "\(String(describing: isLast))")
            #expect(!question.isSending)
        }
    }

    @Test("a switch turned back on while the answer is read stays on, and the answer then asks and turns off nothing")
    func turnedBackOnMeanwhile() async {
        var on = true
        var writes = 0
        var answer: CheckedContinuation<Bool?, Never>?
        let question = SyncOffQuestion(hasPenPals: { true }) { _ in await withCheckedContinuation { answer = $0 } }
        let toggle = question.binding(.courses, Binding(get: { on }, set: { on = $0; writes += 1 }), for: testSignIn)

        toggle.wrappedValue = false
        #expect(!toggle.wrappedValue)
        toggle.wrappedValue = true
        #expect(toggle.wrappedValue)
        #expect(!question.isSending)
        await Task.yield()
        answer?.resume(returning: false)
        await question.reading?.value

        #expect(on)
        #expect(writes == 0)
        #expect(question.asked == nil)
        #expect(!question.isSending)
    }

    @Test("an answer that comes after a sign-out, or after the switch went off another way, asks and turns off nothing")
    func aLateAnswer() async {
        var on = true
        let old = TestSignIn()
        let signedOut = SyncOffQuestion(hasPenPals: { true }) { _ in
            old.signOut()
            return false
        }
        signedOut.binding(.tigerSync, Binding(get: { on }, set: { on = $0 }), for: old.signIn).wrappedValue = false
        await signedOut.reading?.value
        #expect(on)
        #expect(signedOut.asked == nil)

        let offMeanwhile = SyncOffQuestion(hasPenPals: { true }) { _ in
            on = false
            return true
        }
        offMeanwhile.binding(.tigerSync, Binding(get: { on }, set: { on = $0 }), for: testSignIn).wrappedValue = false
        await offMeanwhile.reading?.value
        #expect(offMeanwhile.asked == nil)
    }

    @Test("with a pen pal a switch stays on while the student is asked and while the change is sent, and goes off once the backend took it", arguments: [SyncSwitch.tigerSync, .courses])
    func asksAndWaits(which: SyncSwitch) async throws {
        var on = true
        let question = await Self.question(Binding(get: { on }, set: { on = $0 }), which)
        #expect(on)
        #expect(question.asked?.pausing == which.pausesPenPals)
        var sent: [PenPalPausingSwitch] = []

        let asked = try #require(question.asked)
        let task = try #require(question.turnOff(asked) { which, _ in
            #expect(on)
            sent.append(which)
        })
        #expect(question.isSending)
        #expect(question.asked == nil)
        await task.value

        #expect(!on)
        #expect(sent == [which.pausesPenPals])
        #expect(!question.isSending)
        #expect(!question.showsFailed)
    }

    @Test("a switch stays on and the failure shows when the backend cannot be reached", arguments: [SyncSwitch.tigerSync, .courses])
    func staysOnWithoutTheBackend(which: SyncSwitch) async throws {
        var on = true
        let question = await Self.question(Binding(get: { on }, set: { on = $0 }), which)

        await question.turnOff(try #require(question.asked)) { _, _ in throw URLError(.notConnectedToInternet) }?.value

        #expect(on)
        #expect(question.showsFailed)
        #expect(!question.isSending)
    }

    @Test("an answer for an account that has signed out sends or turns off nothing and shows nothing, and a second answer while one is out sends nothing")
    func staleAnswerAndSecondTap() async throws {
        var on = true
        let plain = Binding(get: { on }, set: { on = $0 })
        let old = TestSignIn()

        let stale = await Self.question(plain, for: old.signIn)
        await stale.turnOff(try #require(stale.asked)) { _, _ in old.signOut() }?.value
        #expect(on)
        let whileSignedIn = TestSignIn()
        let later = await Self.question(plain, for: whileSignedIn.signIn)
        let asked = try #require(later.asked)
        whileSignedIn.signOut()
        #expect(stale.turnOff(asked) { _, _ in Issue.record("sent for an account that had signed out before the answer") } == nil)
        let gone = TestSignIn()
        let failed = await Self.question(plain, for: gone.signIn)
        await failed.turnOff(try #require(failed.asked)) { _, _ in
            gone.signOut()
            throw URLError(.timedOut)
        }?.value
        #expect(!failed.showsFailed)

        let twice = await Self.question(plain)
        let again = try #require(twice.asked)
        let first = twice.turnOff(again) { _, _ in }
        #expect(twice.turnOff(again) { _, _ in Issue.record("sent twice") } == nil)
        await first?.value
        #expect(!on)
    }

    private struct Host: View {
        let question: SyncOffQuestion
        let which: SyncSwitch
        @State private var on = true

        var body: some View {
            Form { Toggle("Switch", isOn: question.binding(which, $on, for: testSignIn)) }
                .syncOffQuestion(question) { _ in }
        }
    }

    @Test("a switch turned off on screen goes back on and the question names it and says every pen pal will be paused, with the off button the destructive one", arguments: [SyncSwitch.tigerSync, .courses])
    func theQuestionOnScreen(which: SyncSwitch) async throws {
        let question = Self.asking()
        let window = try ClubScreensTests.show(Host(question: question, which: which), look: ClubScreensTests.looks[0])
        defer { window.isHidden = true }
        var found: UISwitch?
        try await waitUntil {
            found = window.rootViewController?.view.descendants(ofType: UISwitch.self).first
            return found?.isOn == true
        }
        let toggle = try #require(found)

        toggle.setOn(false, animated: false)
        toggle.sendActions(for: .valueChanged)

        try await waitUntil {
            (window.rootViewController?.presentedViewController as? UIAlertController).map { !$0.isBeingPresented } ?? false
        }
        let alert = try #require(window.rootViewController?.presentedViewController as? UIAlertController)
        #expect(alert.title == String(format: String(localized: "sync_off_title"), String(localized: which.nameKey)))
        #expect(alert.message == String(localized: "sync_off_pen_pals_message"))
        #expect(alert.actions.map(\.title) == [String(localized: "action_turn_off"), String(localized: "action_cancel")])
        #expect(alert.actions.map(\.style) == [.destructive, .cancel])
        try await waitUntil { toggle.isOn }
        window.rootViewController?.dismiss(animated: false)
        try await waitUntil { window.rootViewController?.presentedViewController == nil }
    }
}
