#if os(iOS)
import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct MailSeenQueueTests {
    @MainActor
    struct Harness {
        let prefs = InMemoryMailPreferences()
        let fake: FakeMailClient
        let account = AccountSession()
        let cache = SchoolMailTestDoubles.temporaryCache()
        let queue: MailSeenQueue
        let session: MailPageSession
        var signIn: SignIn { account.currentSignIn }

        init(_ messages: [FakeMailClient.Message]) {
            let fake = FakeMailClient(folders: ["INBOX": messages])
            self.fake = fake
            prefs.inboxUIDValidity = 1
            queue = MailSeenQueue(prefs: prefs)
            session = MailPageSession(idleClose: .milliseconds(10), open: { fake }, account: account, seenQueue: queue)
        }

        func mark(_ isSeen: Bool, _ uids: UInt32...) {
            queue.mark(isSeen, folder: "INBOX", uidValidity: 1, uids: uids, for: signIn)
        }

        func message(uid: UInt32) -> MailMessageViewModel {
            MailMessageViewModel(route: MailMessageRoute(folder: "INBOX", uid: uid, uidValidity: 1), session: session,
                                 folderRoles: [.inbox: "INBOX"], cache: cache, prefs: prefs,
                                 notifier: MailNotifier(center: RecordingNotificationCenter()))
        }

        func flagCalls() async -> [String] { await fake.calls.filter { $0.hasPrefix("setFlag") } }
    }

    @Test func aRequestSendsTheMarksThatWaitFirst() async throws {
        let h = Harness([FakeMailClient.message(uid: 1), FakeMailClient.message(uid: 2), FakeMailClient.message(uid: 3, seen: true)])
        h.mark(true, 1, 2)
        h.mark(false, 3)
        _ = try await h.session.use { try await $0.status(folder: "INBOX") }
        #expect(await h.fake.calls == ["setFlag seen true [1, 2]", "setFlag seen false [3]", "status INBOX"])
        #expect(h.queue.isEmpty)
    }

    @Test func aMailIsSentBeforeTheMarksThatWait() async {
        let h = Harness([FakeMailClient.message(uid: 1)])
        let model = MailComposeViewModel(
            context: MailComposeContext(mode: .new), session: h.session,
            sender: MailAddress(name: nil, address: "b10000000@mail.ntust.edu.tw"),
            folderRoles: [.inbox: "INBOX", .sent: "INBOX", .drafts: "INBOX"], prefs: h.prefs, cache: h.cache, sleep: { _ in }
        )
        await model.prepare()
        h.mark(true, 1)
        model.to = "a@mail.ntust.edu.tw"
        await model.send()
        #expect(await h.fake.sent.count == 1)
        #expect(await h.flagCalls().isEmpty)
        #expect(!h.queue.isEmpty)
    }

    @Test func theLatestMarkOfAMailWins() async {
        let h = Harness([FakeMailClient.message(uid: 1)])
        h.mark(true, 1)
        h.mark(false, 1)
        await h.session.sendWaitingReadMarks()
        #expect(await h.flagCalls() == ["setFlag seen false [1]"])
    }

    @Test func aMarkChangedWhileItIsSentIsSentAgain() async {
        let h = Harness([FakeMailClient.message(uid: 1)])
        h.mark(true, 1)
        await h.fake.holdNext("setFlag")
        let sending = Task { await h.session.sendWaitingReadMarks() }
        await h.fake.waitForArrival("setFlag")
        h.mark(false, 1)
        await h.fake.release("setFlag")
        await sending.value
        await h.session.sendWaitingReadMarks()
        #expect(await h.fake.folders["INBOX"]?.first?.summary.isSeen == false)
        #expect(h.queue.isEmpty)
    }

    @Test func aMarkChangedBeforeItsCommandIsNotSentTheOldWay() async {
        let h = Harness([FakeMailClient.message(uid: 1), FakeMailClient.message(uid: 2, seen: true)])
        h.mark(true, 1)
        h.mark(false, 2)
        await h.fake.holdNext("setFlag")
        let sending = Task { await h.session.sendWaitingReadMarks() }
        await h.fake.waitForArrival("setFlag")
        h.mark(true, 2)
        await h.fake.release("setFlag")
        await sending.value
        #expect(await h.flagCalls() == ["setFlag seen true [1]"])
    }

    @Test func marksWaitThroughARelaunch() async throws {
        let suite = try #require(UserDefaults(suiteName: "MailSeenQueueTests.\(UUID())"))
        let account = AccountSession()
        MailSeenQueue(prefs: MailSettingsStore(defaults: suite))
            .mark(true, folder: "INBOX", uidValidity: 7, uids: [4], for: account.currentSignIn)

        let relaunched = MailSettingsStore(defaults: suite)
        #expect(relaunched.seenMarks == [MailSeenMarks(folder: "INBOX", uidValidity: 7, seen: [4: true])])

        relaunched.reset()
        #expect(MailSeenQueue(prefs: relaunched).isEmpty, "a sign-out leaves nothing for the next account")
    }

    @Test func aMarkOfASignInThatEndedIsNotKept() {
        let h = Harness([FakeMailClient.message(uid: 1)])
        let ended = h.signIn
        h.account.endSignIn()
        h.queue.mark(true, folder: "INBOX", uidValidity: 1, uids: [1], for: ended)
        #expect(h.queue.isEmpty)
    }

    @Test(arguments: [(MailClientError.unreachable, 1), (.serverBusy, 2)])
    func aRequestGoesOnWhileTheServerTakesNoMarks(error: MailClientError, commands: Int) async throws {
        let h = Harness([FakeMailClient.message(uid: 1)])
        h.mark(true, 1)
        h.mark(false, 2)
        await h.fake.update { ($0.setFlagError, $0.statusError) = (error, error) }
        _ = try await h.session.use { try await $0.page(folder: "INBOX", olderThanSequence: nil, pageSize: 10) }
        #expect(await h.flagCalls() == Array(["setFlag seen true [1]", "setFlag seen false [2]"].prefix(commands)))
        #expect(h.prefs.seenMarks == [MailSeenMarks(folder: "INBOX", uidValidity: 1, seen: [1: true, 2: false])])
    }

    @Test func aSignInWhoseAnswerWasLostIsNotRepeatedForTheRequest() async {
        let h = Harness([FakeMailClient.message(uid: 1)])
        h.mark(true, 1)
        await h.fake.update { $0.setFlagError = .signInUnanswered }
        await #expect(throws: MailClientError.signInUnanswered) {
            try await h.session.use { try await $0.status(folder: "INBOX") }
        }
        #expect(await h.fake.calls.contains("status INBOX") == false)
        #expect(!h.queue.isEmpty)
    }

    @Test func aLostSignInOnAnOpenConnectionIsReported() async {
        let fake = FakeMailClient(folders: ["INBOX": []])
        await fake.update { $0.statusError = .signInUnanswered }
        var reports = 0
        let session = MailPageSession(open: { fake }, onLostSignIn: { reports += 1 }, account: AccountSession(),
                                      seenQueue: MailSeenQueue(prefs: InMemoryMailPreferences()))
        await #expect(throws: MailClientError.signInUnanswered) {
            try await session.use { try await $0.status(folder: "INBOX") }
        }
        #expect(reports == 1)
    }

    @Test func aLostConnectionFailsTheRequestAndKeepsTheMarks() async {
        let h = Harness([FakeMailClient.message(uid: 1)])
        h.mark(true, 1)
        await h.fake.update { ($0.setFlagError, $0.statusError) = (.unreachable, .unreachable) }
        await #expect(throws: MailClientError.unreachable) { try await h.session.use { try await $0.status(folder: "INBOX") } }
        #expect(!h.queue.isEmpty)
    }

    @Test func aRefusedPasswordIsTriedOnce() async {
        let h = Harness([FakeMailClient.message(uid: 1)])
        h.mark(true, 1)
        await h.fake.update { $0.setFlagError = .authenticationFailed }
        await #expect(throws: MailClientError.authenticationFailed) { try await h.session.use { _ in } }
        #expect(await !h.fake.calls.contains("status INBOX"))
        #expect(!h.queue.isEmpty)
    }

    @Test func aPasswordRefusedWhileARefusedMarkIsLookedUpReachesTheRequest() async {
        let h = Harness([FakeMailClient.message(uid: 1)])
        h.mark(true, 1)
        await h.fake.update { ($0.setFlagError, $0.summariesError) = (.protocolError("NO"), .authenticationFailed) }
        await #expect(throws: MailClientError.authenticationFailed) { try await h.session.use { _ in } }
        #expect(await !h.fake.calls.contains("status INBOX"))
        #expect(!h.queue.isEmpty)
    }

    @Test func aMarkSentWhileACheckReadsTheMailStillCounts() async {
        let h = Harness([FakeMailClient.message(uid: 3)])
        h.prefs.studentID = "B10000000"
        h.prefs.inboxNextUID = 3
        h.mark(true, 3)
        await h.fake.holdNext("setFlag")
        let sending = Task { await h.session.sendWaitingReadMarks() }
        await h.fake.waitForArrival("setFlag")
        let center = RecordingNotificationCenter()
        let other = FakeMailClient(folders: ["INBOX": [FakeMailClient.message(uid: 3)]])
        await other.holdNext("summaries")
        let checker = MailChecker(prefs: h.prefs, session: h.account, notifier: MailNotifier(center: center),
                                  openSession: { other }, onAuthFailure: { _ in }, seenQueue: h.queue)
        let check = Task { await checker.check() }
        await other.waitForArrival("summaries")
        await h.fake.release("setFlag")
        await sending.value
        #expect(h.queue.isEmpty)
        await other.release("summaries")
        _ = await check.value
        #expect(center.requests.isEmpty)
    }

    @Test func aRefusedMarkIsDroppedAndAnswersWhatTheServerHolds() async throws {
        let h = Harness([FakeMailClient.message(uid: 1), FakeMailClient.message(uid: 2, seen: true)])
        var changes: [MailboxEvents.Event] = []
        h.queue.onServerRefusal = { changes += $0 }
        h.mark(true, 1, 2)
        await h.fake.update { $0.setFlagError = .protocolError("NO") }
        _ = try await h.session.use { try await $0.status(folder: "INBOX") }
        #expect(changes == [.seenRefused(folder: "INBOX", uid: 1, isSeen: false), .seenRefused(folder: "INBOX", uid: 2, isSeen: true)])
        #expect(h.queue.isEmpty)
    }

    @Test func aRefusalSaysNothingOfAMailMarkedTheOtherWaySince() async {
        let h = Harness([FakeMailClient.message(uid: 1)])
        var changes: [MailboxEvents.Event] = []
        h.queue.onServerRefusal = { changes += $0 }
        h.mark(false, 1)
        await h.fake.update { $0.setFlagError = .protocolError("NO") }
        await h.fake.holdNext("setFlag")
        let sending = Task { await h.session.sendWaitingReadMarks() }
        await h.fake.waitForArrival("setFlag")
        h.mark(true, 1)
        await h.fake.release("setFlag")
        await sending.value
        #expect(changes.isEmpty)
        #expect(h.prefs.seenMarks == [MailSeenMarks(folder: "INBOX", uidValidity: 1, seen: [1: true])])
    }

    @Test func aBusyFolderDoesNotHoldBackTheMarksOfAnother() async {
        let h = Harness([FakeMailClient.message(uid: 1)])
        h.queue.mark(true, folder: "Busy", uidValidity: 1, uids: [9], for: h.signIn)
        h.mark(true, 1)
        await h.fake.update { $0.setFlagErrors = ["Busy": .serverBusy] }
        await h.session.sendWaitingReadMarks()
        #expect(h.prefs.seenMarks == [MailSeenMarks(folder: "Busy", uidValidity: 1, seen: [9: true])])
    }

    @Test func aMarkBeingStoredWhenAnotherStudentSignsInIsForgotten() async {
        let h = Harness([])
        let (queue, prefs, ending) = (h.queue, h.prefs, h.signIn)
        let isStoring = DispatchSemaphore(value: 0), mayStore = DispatchSemaphore(value: 0)
        prefs.beforeSeenMarksChange = {
            prefs.beforeSeenMarksChange = nil
            isStoring.signal()
            mayStore.wait()
        }
        await withCheckedContinuation { continuation in
            let work = DispatchGroup()
            DispatchQueue.global().async(group: work) { queue.mark(true, folder: "INBOX", uidValidity: 1, uids: [1], for: ending) }
            isStoring.wait()
            let next = h.account.endSignIn()
            DispatchQueue.global().async(group: work) { MailSeenQueue.forgetAll(in: prefs, for: next) }
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { mayStore.signal() }
            work.notify(queue: .global()) { continuation.resume() }
        }
        #expect(h.queue.isEmpty)
    }

    @Test func marksStayWhileTheConnectionAnswersNothing() async {
        let h = Harness([FakeMailClient.message(uid: 1)])
        h.mark(true, 1)
        await h.fake.update {
            $0.setFlagError = .protocolError("not logged in")
            $0.summariesError = .protocolError("not logged in")
            $0.statusError = .protocolError("not logged in")
        }
        await h.session.sendWaitingReadMarks()
        #expect(h.prefs.seenMarks == [MailSeenMarks(folder: "INBOX", uidValidity: 1, seen: [1: true])])
    }

    @Test func marksOfAFolderThatIsGoneAreDropped() async {
        let h = Harness([FakeMailClient.message(uid: 1)])
        h.queue.mark(true, folder: "Old", uidValidity: 1, uids: [1], for: h.signIn)
        await h.fake.update {
            $0.setFlagError = .protocolError("no such mailbox")
            $0.summariesError = .protocolError("no such mailbox")
        }
        await h.session.sendWaitingReadMarks()
        #expect(h.queue.isEmpty)
    }

    @Test func manyMarksGoInSeveralCommands() async {
        let h = Harness([])
        h.queue.mark(true, folder: "INBOX", uidValidity: 1, uids: Array(1...150), for: h.signIn)
        await h.session.sendWaitingReadMarks()
        #expect(await h.flagCalls() == ["setFlag seen true \(Array(1...100))", "setFlag seen true \(Array(101...150))"])
        #expect(h.queue.isEmpty)
    }

    @Test func aCheckDoesNotWaitForAnotherConnectionThatSendsTheMarks() async {
        let h = Harness([FakeMailClient.message(uid: 3)])
        h.prefs.studentID = "B10000000"
        h.prefs.inboxNextUID = 3
        h.mark(true, 3)
        await h.fake.holdNext("setFlag")
        let sending = Task { await h.session.sendWaitingReadMarks() }
        await h.fake.waitForArrival("setFlag")
        let center = RecordingNotificationCenter()
        let other = FakeMailClient(folders: ["INBOX": [FakeMailClient.message(uid: 3)]])
        let checker = MailChecker(prefs: h.prefs, session: h.account, notifier: MailNotifier(center: center),
                                  openSession: { other }, onAuthFailure: { _ in }, seenQueue: h.queue)
        _ = await checker.check()
        #expect(await other.calls.contains("status INBOX"))
        #expect(center.requests.isEmpty)
        await h.fake.release("setFlag")
        await sending.value
    }

    @Test func marksOfARecreatedFolderAreDropped() async throws {
        let h = Harness([FakeMailClient.message(uid: 1)])
        h.mark(true, 1)
        await h.fake.update { $0.uidValidity["INBOX"] = 2 }
        _ = try await h.session.use { try await $0.status(folder: "INBOX") }
        #expect(await h.fake.folders["INBOX"]?.first?.summary.isSeen == false)
        #expect(h.queue.isEmpty)
    }

    @Test func aCachedMailOpenedWithNoConnectionIsMarkedReadAndSentLater() async throws {
        let message = FakeMailClient.message(uid: 5, text: "hello")
        let h = Harness([message])
        h.cache.savePage(MailFolderPage(folder: "INBOX", uidValidity: 1, messageCount: 1, summaries: [message.summary],
                                        oldestLoadedSequence: nil))
        h.cache.saveDetail(try #require(message.detail), folder: "INBOX", uidValidity: 1, unlessWipedSince: h.cache.wipeCount)
        await h.fake.update {
            $0.setFlagError = .unreachable
            $0.detailError = .unreachable
        }
        let model = h.message(uid: 5)
        await model.load()
        #expect(model.detail?.summary.isSeen == true)
        #expect(h.prefs.seenMarks == [MailSeenMarks(folder: "INBOX", uidValidity: 1, seen: [5: true])])

        await h.fake.update { $0.setFlagError = nil }
        await h.session.sendWaitingReadMarks()
        #expect(await h.fake.folders["INBOX"]?.first?.summary.isSeen == true)
    }

    @Test func aMailMarkedUnreadWithNoConnectionStaysUnreadWhileItIsOpen() async {
        let h = Harness([FakeMailClient.message(uid: 5, seen: true, text: "hello")])
        let model = h.message(uid: 5)
        await model.load()
        await h.fake.update { $0.setFlagError = .unreachable }
        await model.toggleSeen()
        #expect(model.detail?.summary.isSeen == false)
        #expect(model.actionError == nil)

        await h.fake.update { $0.setFlagError = nil }
        await h.session.sendWaitingReadMarks()
        #expect(model.detail?.summary.isSeen == false)
        #expect(await h.fake.folders["INBOX"]?.first?.summary.isSeen == false)
    }

    @Test func aMailMarkedUnreadWhileItIsReadAgainStaysUnread() async throws {
        let message = FakeMailClient.message(uid: 5, seen: true, text: "hello")
        let h = Harness([message])
        h.cache.savePage(MailFolderPage(folder: "INBOX", uidValidity: 1, messageCount: 1, summaries: [message.summary],
                                        oldestLoadedSequence: nil))
        h.cache.saveDetail(try #require(message.detail), folder: "INBOX", uidValidity: 1, unlessWipedSince: h.cache.wipeCount)
        await h.fake.holdNext("detail")
        let model = h.message(uid: 5)
        let load = Task { await model.load() }
        await h.fake.waitForArrival("detail")
        await model.toggleSeen()
        await h.fake.update { $0.folders["INBOX"]?[0].summary.isSeen = true }
        await h.fake.release("detail")
        await load.value
        #expect(model.detail?.summary.isSeen == false)
        #expect(await h.flagCalls() == ["setFlag seen false [5]"])
    }

    @Test func aMailReadHereIsNotNotified() async {
        let h = Harness([FakeMailClient.message(uid: 3)])
        h.prefs.studentID = "B10000000"
        h.prefs.inboxNextUID = 3
        h.mark(true, 3)
        let center = RecordingNotificationCenter()
        let fake = h.fake
        let checker = MailChecker(prefs: h.prefs, session: h.account, notifier: MailNotifier(center: center),
                                  openSession: { fake }, onAuthFailure: { _ in }, seenQueue: h.queue)
        _ = await checker.check()
        #expect(await h.flagCalls() == ["setFlag seen true [3]"])
        #expect(center.requests.isEmpty)
    }

    @Test(arguments: [MailLogins(ended: 1), MailLogins(ended: 1, lastWentUnanswered: true)])
    func marksOpenNoConnectionAfterAnotherOneLoggedInMeanwhile(end: MailLogins) async throws {
        try await expectNoLogin(during: [MailLogins(underWay: 1), MailLogins(underWay: 1), end])
    }

    @Test func marksDoNotRepeatALoginWhoseAnswerWasLostBefore() async throws {
        try await expectNoLogin(during: [MailLogins(ended: 1, lastWentUnanswered: true)])
    }

    private func expectNoLogin(during states: [MailLogins]) async throws {
        let h = Harness([FakeMailClient.message(uid: 1)])
        h.mark(true, 1)
        var waits = 0
        let network = NetworkMonitor(followsSystemPath: false) { .reached }
        network.pathChanged(satisfied: true)
        let sender = MailSeenSender(network: network, session: h.session, delay: { waits += 1 },
                                    logins: { states[min(waits, states.count - 1)] })
        await sender.send()?.value
        #expect(waits == max(states.count - 1, 1))
        #expect(await h.fake.calls.isEmpty)
        #expect(!h.queue.isEmpty)
    }

    @Test func marksAreSentWhenTheNetworkComesBack() async throws {
        let h = Harness([FakeMailClient.message(uid: 1)])
        let network = NetworkMonitor(followsSystemPath: false) { .reached }
        network.pathChanged(satisfied: false)
        let sender = MailSeenSender(network: network, session: h.session, delay: {}, logins: { MailLogins() })
        h.mark(true, 1)
        sender.send()
        #expect(await h.flagCalls().isEmpty)

        network.pathChanged(satisfied: true)
        try await waitUntil { h.queue.isEmpty }
        #expect(await h.flagCalls() == ["setFlag seen true [1]"])
        withExtendedLifetime(sender) {}
    }
}
#endif
