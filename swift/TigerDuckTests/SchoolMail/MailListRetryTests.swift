#if os(iOS)
import Foundation
import Testing
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct MailListRetryTests {
    private typealias Fixture = MailListViewModelTests

    private static func load(_ model: MailListViewModel, waitingOn sleeper: ManualSleeper) -> Task<Void, Never> {
        let policy = TransientRetry.Policy(
            delays: TransientRetry.Policy.standard.delays, sleep: { await sleeper.sleep(for: $0) }
        ) { .init() }
        return Task { await TransientRetry.$policyForTesting.withValue(policy) { await model.load() } }
    }

    @Test("a load the network failed is asked again while the dot spins, over the folders that answered")
    func asksAgain() async throws {
        let h = Fixture.harness(inboxCount: 2, sentUIDs: [1])
        await h.fake.update { $0.pageErrors[Fixture.sent] = .unreachable }
        let sleeper = ManualSleeper()

        let load = Self.load(h.model, waitingOn: sleeper)
        try await sleeper.waitUntilArmed()
        #expect(h.model.isSyncing && h.model.serverStatus != .failed)
        #expect(h.model.rows.count == 2, "the folder that answered shows meanwhile")
        await h.fake.update { $0.pageErrors = [:] }
        await sleeper.fire()
        await load.value

        #expect(h.model.serverStatus == .ok && !h.model.isRefreshing)
        #expect(h.model.rows.count == 3)
    }

    @Test("a folder that starts over during the wait is read again")
    func aFolderChangedMeanwhileComesBack() async throws {
        let h = Fixture.harness(inboxCount: 2, sentUIDs: [1])
        await h.fake.update { $0.pageErrors[Fixture.sent] = .unreachable }
        let sleeper = ManualSleeper()
        let load = Self.load(h.model, waitingOn: sleeper)
        try await sleeper.waitUntilArmed()

        await h.model.recoverFromFolderChange("INBOX")
        await h.fake.update { $0.pageErrors = [:] }
        await sleeper.fire()
        await load.value

        #expect(h.model.serverStatus == .ok)
        #expect(h.model.rows.count == 3)
    }

    @Test("a server that stays away turns the dot red after the last try")
    func givesUp() async throws {
        let h = Fixture.harness(open: { throw MailClientError.unreachable })
        let sleeper = ManualSleeper()

        let load = Self.load(h.model, waitingOn: sleeper)
        for wait in 1...3 {
            try await sleeper.waitUntilArmed(atLeast: wait)
            #expect(h.model.serverStatus != .failed)
            await sleeper.fire()
        }
        await load.value

        #expect(h.model.serverStatus == .failed)
        #expect(await sleeper.requestedDurations == TransientRetry.Policy.standard.delays)
    }

    @Test("a sign-in refused, cut off or turned away is not sent again", arguments: [
        MailClientError.authenticationFailed, .signInUnanswered, .serverBusy, .certificateRejected,
    ])
    func refusalsAreReportedAtOnce(refusal: MailClientError) async {
        var opens = 0
        let h = Fixture.harness(open: {
            opens += 1
            throw refusal
        })
        let sleeper = ManualSleeper()

        await Self.load(h.model, waitingOn: sleeper).value

        #expect(h.model.serverStatus == .failed)
        #expect(opens == 1)
        #expect(await sleeper.requestedDurations.isEmpty)
    }

    @Test("a sign-in lost at the second folder, or on the way to older mail, ends the load", arguments: [true, false])
    func aLostSignInEndsTheLoad(atTheSecondFolder: Bool) async {
        let h = Fixture.harness(inboxCount: 60, sentUIDs: [1])
        await h.fake.update { fake in
            fake.folders["INBOX"] = fake.folders["INBOX"]?.map { message in
                var message = message
                message.summary.isDeleted = message.summary.uid > 10
                return message
            }
            if atTheSecondFolder {
                fake.pageErrors[Fixture.sent] = .signInUnanswered
            } else {
                fake.olderPageError = .signInUnanswered
            }
        }
        let sleeper = ManualSleeper()

        await Self.load(h.model, waitingOn: sleeper).value

        #expect(h.model.serverStatus == .failed)
        #expect(await h.fake.pageRequests.filter { $0.hasPrefix("INBOX ") }.count == (atTheSecondFolder ? 1 : 2))
        #expect(await h.fake.calls.contains("logout"), "the connection without a password is given up")
    }

    @Test("a load that waits does not sign in after another read lost the answer to a sign-in")
    func aSignInLostMeanwhileEndsTheLoad() async throws {
        let h = Fixture.harness(inboxCount: 2)
        await h.fake.update { $0.pageError = .unreachable }
        let sleeper = ManualSleeper()
        let load = Self.load(h.model, waitingOn: sleeper)
        try await sleeper.waitUntilArmed()
        let asked = await h.fake.pageRequests.count

        try? await h.model.session.use { _ in throw MailClientError.signInUnanswered }
        await sleeper.fire()
        await load.value

        #expect(h.model.serverStatus == .failed)
        #expect(await h.fake.pageRequests.count == asked)
    }

    @Test("a sign-in lost at the second folder keeps the mail of the first")
    func aLostSignInKeepsWhatCame() async {
        let h = Fixture.harness(inboxCount: 2, sentUIDs: [1])
        await h.fake.update { $0.pageErrors[Fixture.sent] = .signInUnanswered }
        let sleeper = ManualSleeper()

        await Self.load(h.model, waitingOn: sleeper).value

        #expect(h.model.serverStatus == .failed)
        #expect(h.model.rows.count == 2)
        #expect(await sleeper.requestedDurations.isEmpty)
        #expect(await h.fake.calls.contains("logout"), "the connection without a password is given up")
    }

    private static func onlyOldMail(olderPageError: MailClientError) async -> Fixture.Harness {
        let h = Fixture.harness(inboxCount: 60)
        await h.fake.update { fake in
            fake.folders["INBOX"] = fake.folders["INBOX"]?.map { message in
                var message = message
                message.summary.isDeleted = message.summary.uid > 10
                return message
            }
            fake.olderPageError = olderPageError
        }
        return h
    }

    @Test("an account refused on the way to older mail is no empty mailbox", arguments: [
        MailClientError.serverBusy, .authenticationFailed,
    ])
    func aWalkBackRefusedIsAFailure(error: MailClientError) async {
        let h = await Self.onlyOldMail(olderPageError: error)
        await h.model.load()
        #expect(h.model.serverStatus != .ok)
    }

    @Test("a newest page of deleted mail alone is asked again when the network drops on the way to older mail")
    func aWalkBackCutOffIsAskedAgain() async throws {
        let h = await Self.onlyOldMail(olderPageError: .unreachable)
        let sleeper = ManualSleeper()
        let load = Self.load(h.model, waitingOn: sleeper)
        try await sleeper.waitUntilArmed()
        await h.fake.update { $0.olderPageError = nil }
        await sleeper.fire()
        await load.value

        #expect(h.model.serverStatus == .ok)
        #expect(h.model.rows.count == 10)
    }

    @Test("a refresh the user asks for ends the wait")
    func refreshHurries() async throws {
        let h = Fixture.harness(inboxCount: 2)
        await h.fake.update { $0.pageError = .unreachable }
        let sleeper = ManualSleeper()
        let load = Self.load(h.model, waitingOn: sleeper)
        try await sleeper.waitUntilArmed()
        await h.fake.update { $0.pageError = nil }

        await h.model.refresh()
        await load.value

        #expect(h.model.serverStatus == .ok)
        #expect(await sleeper.requestedDurations.count == 1)
    }

    @Test("a folder chosen during the wait ends the retries of the one before it")
    func anotherFolderEndsTheRetries() async throws {
        let h = Fixture.harness(inboxCount: 2, sentUIDs: [1])
        await h.fake.update { $0.pageErrors["INBOX"] = .unreachable }
        let sleeper = ManualSleeper()
        let load = Self.load(h.model, waitingOn: sleeper)
        try await sleeper.waitUntilArmed()

        await h.model.select(.real(Fixture.sent))
        let asked = await h.fake.pageRequests.filter { $0.hasPrefix("INBOX ") }.count
        await sleeper.fire()
        await load.value

        #expect(h.model.serverStatus == .ok)
        #expect(await h.fake.pageRequests.filter { $0.hasPrefix("INBOX ") }.count == asked)
    }

    @Test("a load left waiting reports nothing over the one that followed it into the same folder")
    func theFolderChosenAgainLoadsOnItsOwn() async throws {
        let h = Fixture.harness(inboxCount: 2, sentUIDs: [1])
        await h.fake.update { $0.pageErrors["INBOX"] = .unreachable }
        let sleeper = ManualSleeper()
        let load = Self.load(h.model, waitingOn: sleeper)
        try await sleeper.waitUntilArmed()
        let first = h.model.selection

        await h.model.select(.real(Fixture.sent))
        await h.fake.update { $0.pageErrors = [:] }
        await h.model.select(first)
        await h.fake.update { $0.pageErrors["INBOX"] = .unreachable }
        let asked = await h.fake.pageRequests.count
        await sleeper.fire()
        await load.value

        #expect(h.model.serverStatus == .ok)
        #expect(await h.fake.pageRequests.count == asked)
    }
}
#endif
