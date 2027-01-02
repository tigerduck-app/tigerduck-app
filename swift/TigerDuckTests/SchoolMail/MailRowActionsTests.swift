#if os(iOS)
import Foundation
import SwiftMail
import Testing
@testable import TigerDuck

@MainActor
struct MailRowActionsTests {
    nonisolated static let trash = MailFolderRole.trash.imapName
    nonisolated static let course = "Moodle &irJ6C4oOitZTQA-"

    struct Harness {
        let list: MailListViewModel
        let actions: MailRowActions
        let fake: FakeMailClient
        let cache: MailCache
        let account: AccountSession

        @MainActor
        func row(_ uid: UInt32) throws -> MailListRow {
            try #require(list.rows.first { $0.uid == uid })
        }
    }

    static func harness(withTrash: Bool = true, storesFlagged: Set<String>? = nil, loads: Bool = true) async -> Harness {
        var folders: [String: [FakeMailClient.Message]] = [
            "INBOX": (1...3).map { FakeMailClient.message(uid: $0, subject: "公告 \($0)", seen: $0 == 2) },
            course: [],
        ]
        if withTrash { folders[trash] = [FakeMailClient.message(uid: 1, subject: "舊信")] }
        let fake = FakeMailClient(folders: folders)
        await fake.update {
            $0.foldersStoringFlagged = storesFlagged
            $0.createFolderError = .protocolError("NO")
        }
        let cache = SchoolMailTestDoubles.temporaryCache()
        let account = AccountSession()
        let session = MailPageSession(idleClose: .milliseconds(10), open: { fake }, account: account,
                                      seenQueue: MailSeenQueue(prefs: InMemoryMailPreferences()))
        let list = MailListViewModel(session: session, account: account, cache: cache, noteSeenByPage: { _, _ in },
                                     signOutEvents: NotificationCenter(),
                                     warmDelay: { try? await Task.sleep(for: .seconds(86_400)) },
                                     catchUpDelay: { try? await Task.sleep(for: .seconds(86_400)) })
        let actions = MailRowActions(prefs: InMemoryMailPreferences(), notifier: MailNotifier(center: RecordingNotificationCenter()))
        if loads {
            await list.load()
            await list.background.flagStorage.wait()
        }
        list.showRefusedReadMarks()
        return Harness(list: list, actions: actions, fake: fake, cache: cache, account: account)
    }

    @Test func aFullSwipeRunsTrashWhichSitsAtTheEdgeBesideFlagAndMore() {
        #expect(MailRowAction.trailing(canFlag: true) == [.trash, .toggleFlag, .more])
        #expect(MailRowAction.trailing(canFlag: false) == [.trash, .more])
    }

    @Test func flagIsOfferedWhereTheServerKeepsItAndAskedOncePerFolder() async throws {
        let h = await Self.harness()
        #expect(h.list.canFlag("INBOX"))
        await h.list.load()
        await h.list.background.flagStorage.wait()
        #expect(await h.fake.calls.filter { $0 == "storesFlagged INBOX" }.count == 1)
    }

    @Test func flagIsHiddenWhenTheFoldersPermanentFlagsLackIt() async throws {
        let h = await Self.harness(storesFlagged: [])
        #expect(!h.list.canFlag("INBOX"))
        #expect(await h.fake.calls.contains("storesFlagged INBOX"))
    }

    @Test func aFlagStorageAnswerThatArrivesAfterTheSignInEndsIsDropped() async throws {
        let h = await Self.harness(loads: false)
        await h.fake.holdNext("storesFlagged")
        let loading = Task { await h.list.load() }
        await h.fake.waitForArrival("storesFlagged")
        h.account.endSignIn()
        await h.fake.release("storesFlagged")
        await loading.value
        await h.list.background.flagStorage.wait()
        #expect(!h.list.canFlag("INBOX"))
    }

    @Test func theListFinishesLoadingWithoutWaitingForTheFlagCheck() async throws {
        let h = await Self.harness(loads: false)
        await h.fake.holdNext("storesFlagged")
        let loading = Task { await h.list.load() }
        await h.fake.waitForArrival("storesFlagged")
        #expect(!h.list.status.isRefreshing)
        #expect(h.list.status.loadState == .loaded)
        await h.fake.release("storesFlagged")
        await loading.value
    }

    @Test(arguments: [false, true])
    func theNextAccountChecksItsFoldersWhileTheLastAccountsCheckIsHeld(signsOut: Bool) async throws {
        let h = await Self.harness(loads: false)
        await h.fake.hold("storesFlagged")
        await h.list.load()
        await h.fake.waitForArrival("storesFlagged")
        h.account.endSignIn()
        if signsOut { h.list.resetForAccountChange() }
        await h.list.load()
        await h.fake.release("storesFlagged")
        await h.list.background.flagStorage.wait()
        #expect(h.list.canFlag("INBOX"))
        #expect(await h.fake.calls.filter { $0 == "storesFlagged INBOX" }.count == 2)
    }

    @Test func aFolderOpenedWhileTheFlagCheckRunsIsCheckedToo() async throws {
        let h = await Self.harness(loads: false)
        await h.fake.holdNext("storesFlagged")
        await h.list.load()
        await h.fake.waitForArrival("storesFlagged")
        #expect(!h.list.targets.contains(Self.trash))
        await h.list.select(.real(Self.trash))
        await h.fake.release("storesFlagged")
        await h.list.background.flagStorage.wait()
        #expect(h.list.canFlag(Self.trash))
        #expect(await h.fake.calls.contains("storesFlagged \(Self.trash)"))
    }

    @Test(arguments: [
        ([Flag.seen, .answered, .flagged, .deleted, .draft], true),
        ([Flag.seen, .custom("wildcard")], true),
        ([Flag.seen, .answered, .deleted, .draft], false),
        ([Flag](), false),
    ])
    func permanentFlagsDecideWhetherAFlagIsKept(flags: [Flag], kept: Bool) {
        #expect(MailIMAPCommands.storesFlagged(permanentFlags: flags) == kept)
    }

    @Test func flaggingMarksTheRowAndStoresTheFlagOnTheServer() async throws {
        let h = await Self.harness()
        await h.actions.toggle(.flagged, try h.row(3), in: h.list)
        #expect(try h.row(3).summary.isFlagged)
        #expect(await h.fake.calls.contains("setFlag flagged true [3]"))
        #expect(await h.fake.folders["INBOX"]?.first { $0.summary.uid == 3 }?.summary.isFlagged == true)
        await h.list.waitForCacheWrites()
        #expect(h.cache.loadPage(folder: "INBOX")?.summaries.first { $0.uid == 3 }?.isFlagged == true)

        await h.actions.toggle(.flagged, try h.row(3), in: h.list)
        #expect(try !h.row(3).summary.isFlagged)
        #expect(await h.fake.calls.contains("setFlag flagged false [3]"))
    }

    @Test(arguments: [MailFlag.seen, .flagged])
    func aRefusedTogglePutsTheRowBackAndShowsWhy(flag: MailFlag) async throws {
        let h = await Self.harness()
        await h.fake.update { $0.setFlagError = .protocolError("NO") }
        await h.actions.toggle(flag, try h.row(3), in: h.list)
        #expect(try !h.row(3).summary.isSeen && !h.row(3).summary.isFlagged)
        #expect(h.list.status.actionError == MailAccountManager.LoginError(MailClientError.protocolError("NO")).message)
    }

    @Test func theOpenedMailTakesTheRowsFlagAndShowsIt() async throws {
        let h = await Self.harness()
        let mail = h.actions.message(try h.row(3), in: h.list)
        await mail.load()

        await h.actions.toggleFlag(of: mail, in: h.list)
        #expect(mail.detail?.summary.isFlagged == true)
        #expect(try h.row(3).summary.isFlagged)
        #expect(await h.fake.folders["INBOX"]?.first { $0.summary.uid == 3 }?.summary.isFlagged == true)

        await h.actions.toggle(.flagged, try h.row(3), in: h.list)
        #expect(mail.detail?.summary.isFlagged == false)
        await h.fake.update { $0.detailError = .unreachable }
        let reopened = h.actions.message(try h.row(3), in: h.list)
        await h.actions.toggle(.flagged, try h.row(3), in: h.list)
        await h.list.waitForCacheWrites()
        await reopened.load()
        #expect(reopened.detail?.summary.isFlagged == true, "the stored mail has the list's flag, not its own older one")
    }

    @Test func aFlagSetElsewhereReachesTheListWithTheOpenedMailAndOutlastsReopeningOffline() async throws {
        let h = await Self.harness()
        func flagElsewhere(_ isFlagged: Bool) async {
            await h.fake.update { client in
                guard let index = client.folders["INBOX"]?.firstIndex(where: { $0.summary.uid == 3 }) else { return }
                client.folders["INBOX"]?[index].summary.flagged = isFlagged
            }
        }
        let mail = h.actions.message(try h.row(3), in: h.list)
        for isFlagged in [true, false, true] {
            await flagElsewhere(isFlagged)
            await mail.load()
            #expect(try h.row(3).summary.isFlagged == isFlagged)
        }

        await h.list.waitForCacheWrites()
        await h.fake.update { $0.detailError = .unreachable }
        let reopened = h.actions.message(try h.row(3), in: h.list)
        await reopened.load()
        #expect(reopened.detail?.summary.isFlagged == true)
    }

    @Test func aRefusedFlagGoesBackInTheOpenedMailAndSaysWhyThere() async throws {
        let h = await Self.harness()
        let mail = h.actions.message(try h.row(3), in: h.list)
        await mail.load()
        await h.fake.update { $0.setFlagError = .protocolError("NO") }

        await h.actions.toggle(.flagged, try h.row(3), in: h.list)

        #expect(mail.detail?.summary.isFlagged == false)
        #expect(mail.actionError == MailAccountManager.LoginError(MailClientError.protocolError("NO")).message)
    }

    @Test(arguments: [false, true])
    func aFlagSetWhileTheOpenedMailLoadsOutlastsTheAnswer(loadedBefore: Bool) async throws {
        let h = await Self.harness()
        let mail = h.actions.message(try h.row(3), in: h.list)
        if loadedBefore { await mail.load() }
        await h.fake.holdNext("detail")
        let loading = Task { await mail.load() }
        await h.fake.waitForArrival("detail")
        let flagging = Task { await h.actions.toggle(.flagged, try h.row(3), in: h.list) }
        try await waitUntil { (try? h.row(3).summary.isFlagged) == true }
        await h.fake.release("detail")
        await loading.value
        _ = await flagging.result
        #expect(mail.detail?.summary.isFlagged == true)
        #expect(try h.row(3).summary.isFlagged)
    }

    @Test func aSecondToggleWhileTheFirstIsInFlightIsIgnored() async throws {
        let h = await Self.harness()
        await h.fake.update { $0.setFlagError = .protocolError("NO") }
        await h.fake.holdNext("setFlag")
        let row = try h.row(3)
        let first = Task { await h.actions.toggle(.flagged, row, in: h.list) }
        await h.fake.waitForArrival("setFlag")
        await h.fake.stopHolding("setFlag")
        await h.actions.toggle(.flagged, try h.row(3), in: h.list)
        await h.fake.release("setFlag")
        await first.value
        #expect(await h.fake.calls.filter { $0.hasPrefix("setFlag flagged") }.count == 1)
        #expect(try !h.row(3).summary.isFlagged)
    }

    @Test func aFlagSetWhileARefreshIsInFlightOutlastsIt() async throws {
        let h = await Self.harness()
        let row = try h.row(3)
        await h.fake.holdNext("page")
        let refresh = Task { await h.list.load() }
        await h.fake.waitForArrival("page")
        let flagging = Task { await h.actions.toggle(.flagged, row, in: h.list) }
        try await waitUntil { (try? h.row(3).summary.isFlagged) == true }
        await h.fake.release("page")
        await refresh.value
        await flagging.value
        #expect(try h.row(3).summary.isFlagged)
    }

    @Test func readAndFlagChangedDuringOneRefreshBothOutlastItInTheListAndCache() async throws {
        let h = await Self.harness()
        await h.fake.holdNext("page")
        let refresh = Task { await h.list.load() }
        await h.fake.waitForArrival("page")
        await h.fake.hold("setFlag")
        let row = try h.row(3)
        let reading = Task { await h.actions.toggle(.seen, row, in: h.list) }
        let flagging = Task { await h.actions.toggle(.flagged, row, in: h.list) }
        try await waitUntil { (try? h.row(3).summary).map { $0.isSeen && $0.isFlagged } == true }
        await h.fake.release("page")
        await refresh.value
        #expect(try h.row(3).summary.isSeen && h.row(3).summary.isFlagged)
        await h.list.waitForCacheWrites()
        let cached = try #require(h.cache.loadPage(folder: "INBOX")?.summaries.first { $0.uid == 3 })
        #expect(cached.isSeen && cached.isFlagged)
        await h.fake.release("setFlag")
        await reading.value
        await flagging.value
    }

    @Test func swipingRightTogglesReadOnTheServer() async throws {
        let h = await Self.harness()
        h.actions.perform(.toggleRead, on: try h.row(3), in: h.list)
        try await waitUntil { (try? h.row(3).summary.isSeen) == true }
        await h.fake.waitForArrival("setFlag")
        #expect(await h.fake.calls.contains("setFlag seen true [3]"))
    }

    @Test func aFullSwipeMovesTheMailToTrashWithoutAsking() async throws {
        let h = await Self.harness()
        await h.actions.trash(try h.row(3), in: h.list)
        #expect(h.actions.deletingForever == nil)
        #expect(!h.list.rows.contains { $0.uid == 3 })
        #expect(await h.fake.folders[Self.trash]?.map(\.summary.subject) == ["舊信", "公告 3"])
        #expect(await h.fake.folders["INBOX"]?.contains { $0.summary.uid == 3 } == false)
        #expect(h.list.status.actionError == nil)
    }

    @Test(arguments: [false, true])
    func aDeletedMailLeavesTheListAtOnceAndComesBackOnlyWhenTheServerRefuses(refused: Bool) async throws {
        let h = await Self.harness()
        let row = try h.row(3)
        if refused { await h.fake.update { $0.copyError = .unreachable } }
        await h.fake.holdNext("copy")
        h.actions.perform(.trash, on: row, in: h.list)
        #expect(h.actions.leaving == [row.id])
        await h.fake.waitForArrival("copy")
        #expect(h.actions.leaving == [row.id] && h.list.rows.contains { $0.id == row.id })
        await h.fake.release("copy")
        try await waitUntil { h.actions.leaving.isEmpty }
        #expect(h.list.rows.contains { $0.id == row.id } == refused)
    }

    @Test(arguments: [false, true])
    func aMailInTrashStaysOutOfTheListUntilTheQuestionIsAnswered(confirmed: Bool) async throws {
        let h = await Self.harness()
        await h.list.select(.real(Self.trash))
        let row = try h.row(1)
        h.actions.perform(.trash, on: row, in: h.list)
        try await waitUntil { h.actions.deletingForever != nil }
        #expect(h.actions.leaving == [row.id])
        if confirmed {
            h.actions.confirmDeletingForever(try #require(h.actions.deletingForever), in: h.list)
            h.actions.cancelDeletingForever()
            #expect(h.actions.leaving == [row.id])
        } else {
            h.actions.cancelDeletingForever()
        }
        try await waitUntil { h.actions.leaving.isEmpty }
        #expect(h.list.rows.contains { $0.id == row.id } != confirmed)
    }

    @Test func aSecondQuestionPutsTheFirstMailBack() async throws {
        let h = await Self.harness(withTrash: false)
        h.actions.perform(.trash, on: try h.row(3), in: h.list)
        h.actions.perform(.trash, on: try h.row(2), in: h.list)
        try await waitUntil { h.actions.leaving.count == 1 }
        #expect(h.actions.leaving.map(\.uid) == [h.actions.deletingForever?.route.uid])
    }

    @Test func aFullSwipeInsideTrashAsksBeforeDeletingForever() async throws {
        let h = await Self.harness()
        await h.list.select(.real(Self.trash))
        await h.actions.trash(try h.row(1), in: h.list)
        let model = try #require(h.actions.deletingForever)
        #expect(!(await h.fake.calls).contains { $0.hasPrefix("setFlag") || $0.hasPrefix("copy") })
        #expect(h.list.rows.contains { $0.uid == 1 })

        h.actions.cancelDeletingForever()
        await h.actions.deleteForever(model, in: h.list)
        #expect(h.list.rows.isEmpty)
        #expect(await h.fake.folders[Self.trash]?.isEmpty == true)
    }

    @Test func withNoTrashFolderTheSwipeAsksBeforeDeletingForever() async throws {
        let h = await Self.harness(withTrash: false)
        await h.actions.trash(try h.row(3), in: h.list)
        #expect(h.actions.deletingForever?.route.uid == 3)
        #expect(await h.fake.calls.contains("createFolder \(Self.trash)"))
        #expect(!(await h.fake.calls).contains { $0.hasPrefix("copy") })
        #expect(await h.fake.folders["INBOX"]?.count == 3)
    }

    @Test(arguments: [false, true])
    func aSwipeWhoseSignInEndsWhileTrashIsMadeNeitherMovesNorAsks(trashCreated: Bool) async throws {
        let h = await Self.harness(withTrash: false)
        if trashCreated { await h.fake.update { $0.createFolderError = nil } }
        let row = try h.row(3)
        await h.fake.holdNext("createFolder")
        let swiping = Task { await h.actions.trash(row, in: h.list) }
        await h.fake.waitForArrival("createFolder")
        h.account.endSignIn()
        await h.fake.release("createFolder")
        await swiping.value
        #expect(h.actions.deletingForever == nil)
        #expect(!(await h.fake.calls).contains { $0.hasPrefix("copy") || $0.hasPrefix("move") || $0.hasPrefix("setFlag") })
        #expect(await h.fake.folders["INBOX"]?.count == 3)
        #expect(h.list.status.actionError == nil)
    }

    @Test func aSecondSwipeWhileTheFirstIsInFlightIsIgnored() async throws {
        let h = await Self.harness()
        let row = try h.row(3)
        await h.fake.hold("copy")
        let first = Task { await h.actions.trash(row, in: h.list) }
        await h.fake.waitForArrival("copy")
        await h.actions.trash(row, in: h.list)
        await h.fake.release("copy")
        await first.value
        #expect((await h.fake.calls).filter { $0.hasPrefix("copy ") }.count == 1)
        #expect(await h.fake.folders[Self.trash]?.count == 2)
    }

    @Test func movingFilesTheMailInTheChosenFolder() async throws {
        let h = await Self.harness()
        h.actions.perform(.move, on: try h.row(2), in: h.list)
        let model = try #require(h.actions.moving)
        await h.actions.move(model, to: Self.course, in: h.list)
        #expect(!h.list.rows.contains { $0.uid == 2 })
        #expect(await h.fake.folders[Self.course]?.map(\.summary.subject) == ["公告 2"])
    }

    @Test func aFailedMoveKeepsTheRowAndShowsWhy() async throws {
        let h = await Self.harness()
        await h.fake.update { $0.copyError = .unreachable }
        h.actions.perform(.move, on: try h.row(2), in: h.list)
        await h.actions.move(try #require(h.actions.moving), to: Self.course, in: h.list)
        #expect(h.list.rows.contains { $0.uid == 2 })
        #expect(h.list.status.actionError == MailAccountManager.LoginError(MailClientError.unreachable).message)
    }

    @Test func aMoveThatFailsAfterTheSignInEndsShowsNoError() async throws {
        let h = await Self.harness()
        h.actions.perform(.move, on: try h.row(2), in: h.list)
        let pending = try #require(h.actions.moving)
        await h.fake.update { $0.copyError = .unreachable }
        await h.fake.holdNext("copy")
        let moving = Task { await h.actions.move(pending, to: Self.course, in: h.list) }
        await h.fake.waitForArrival("copy")
        h.account.endSignIn()
        await h.fake.release("copy")
        await moving.value
        #expect(h.list.status.actionError == nil)
    }

    @Test func aFolderChosenAfterTheSignInEndsMovesNothing() async throws {
        let h = await Self.harness()
        h.actions.perform(.move, on: try h.row(2), in: h.list)
        let pending = try #require(h.actions.moving)
        h.account.endSignIn()
        await h.actions.move(pending, to: Self.course, in: h.list)
        #expect(!(await h.fake.calls).contains { $0.hasPrefix("copy") || $0.hasPrefix("move") })
        #expect(await h.fake.folders[Self.course]?.isEmpty == true)
        #expect(h.list.status.actionError == nil)
    }

    @Test func aReplyFromTheListQuotesTheMailTheMessageScreenWouldLoad() async throws {
        let h = await Self.harness()
        let context = try #require(await h.actions.compose(.reply, row: try h.row(3), in: h.list))
        #expect(context.mode == .reply)
        #expect(context.message?.folder == "INBOX")
        #expect(context.message?.uid == 3)
        #expect(context.original?.subject == "公告 3")
        #expect(context.original?.bodyText.contains("body") == true)
        #expect(h.actions.composing == nil)
    }

    @Test func aReplyWhoseMailArrivesAfterTheSignInEndsOpensNothing() async throws {
        let h = await Self.harness()
        let row = try h.row(2)
        await h.fake.holdNext("detail")
        let replying = Task { await h.actions.compose(.reply, row: row, in: h.list) }
        await h.fake.waitForArrival("detail")
        h.account.endSignIn()
        await h.fake.release("detail")
        #expect(await replying.value == nil)
        #expect(h.list.status.actionError == nil)
    }

    @Test func aReplyDroppedWhileItsMailLoadsOpensNothing() async throws {
        let h = await Self.harness()
        let row = try h.row(2)
        await h.fake.holdNext("detail")
        let replying = Task { await h.actions.compose(.reply, row: row, in: h.list) }
        await h.fake.waitForArrival("detail")
        h.actions.dropPendingReply()
        await h.fake.release("detail")
        #expect(await replying.value == nil)
        #expect(h.list.status.actionError == nil)
        #expect(await h.actions.compose(.reply, row: row, in: h.list) != nil)
    }

    @Test func aReplyChosenAgainWhileItsMailLoadsOpensOnce() async throws {
        let h = await Self.harness()
        let row = try h.row(2)
        await h.fake.holdNext("detail")
        let replying = Task { await h.actions.compose(.reply, row: row, in: h.list) }
        await h.fake.waitForArrival("detail")
        #expect(await h.actions.compose(.reply, row: row, in: h.list) == nil)
        #expect(h.actions.composing == .reply)
        await h.fake.release("detail")
        #expect(await replying.value != nil)
        #expect(h.actions.composing == nil)
    }

    @Test func aReplyWhoseMailCannotLoadOpensNothingAndShowsWhy() async throws {
        let h = await Self.harness()
        await h.fake.update { $0.detailError = .unreachable }
        #expect(await h.actions.compose(.forward, row: try h.row(3), in: h.list) == nil)
        #expect(h.list.status.actionError == MailAccountManager.LoginError(MailClientError.unreachable).message)
    }

    @Test func theMoreSwipeOpensTheSheetForItsRow() async throws {
        let h = await Self.harness()
        h.actions.perform(.more, on: try h.row(1), in: h.list)
        #expect(h.actions.sheet.value?.row.uid == 1)
    }

    @Test func aReplyToAStoredMailDoesNotWaitForTheServer() async throws {
        let h = await Self.harness()
        let row = try h.row(3)
        await h.actions.message(row, in: h.list).load()
        await h.fake.update { $0.detailError = .unreachable }
        #expect(await h.actions.compose(.reply, row: row, in: h.list)?.original?.bodyText.contains("body") == true)
        #expect(h.list.status.actionError == nil)
    }

    @Test(arguments: [MailRowAction.trash, .move, .toggleFlag, .toggleRead, .compose(.reply)])
    func aSheetChoiceAfterTheSignInThatOpenedItEndsTouchesNoMail(action: MailRowAction) async throws {
        let h = await Self.harness()
        h.actions.perform(.more, on: try h.row(3), in: h.list)
        let opened = try #require(h.actions.sheet.value)
        h.account.endSignIn()
        #expect(h.actions.sheet.value == nil)

        let (row, signIn) = (opened.row, opened.signIn)
        switch action {
        case .trash: await h.actions.trash(row, in: h.list, for: signIn)
        case .move:
            h.actions.perform(.move, on: row, in: h.list, for: signIn)
            #expect(h.actions.moving == nil)
            await h.actions.move(h.actions.message(row, in: h.list, for: signIn), to: Self.course, in: h.list)
        case .toggleFlag: await h.actions.toggle(.flagged, row, in: h.list, for: signIn)
        case .toggleRead: await h.actions.toggle(.seen, row, in: h.list, for: signIn)
        case .compose(let mode): #expect(await h.actions.compose(mode, row: row, in: h.list, for: signIn) == nil)
        case .more: break
        }

        #expect(!(await h.fake.calls).contains { $0.hasPrefix("copy") || $0.hasPrefix("setFlag") || $0.hasPrefix("detail") })
        #expect(await h.fake.folders["INBOX"]?.map(\.summary.isFlagged) == [false, false, false])
        #expect(await h.fake.folders[Self.course]?.isEmpty == true)
        let shown = try h.row(3).summary
        #expect(!shown.isFlagged && !shown.isSeen)
    }

    enum SheetChoice: CaseIterable { case trash, deleteForever, move, flag, read }

    @Test(arguments: SheetChoice.allCases)
    func aSheetChoiceAfterTheFolderIsRecreatedLeavesTheMailThatReusedItsUIDAlone(choice: SheetChoice) async throws {
        let h = await Self.harness(withTrash: choice != .deleteForever)
        h.actions.perform(.more, on: try h.row(3), in: h.list)
        let row = try #require(h.actions.sheet.value?.row)
        await h.fake.update {
            $0.uidValidity["INBOX"] = 2
            $0.folders["INBOX"] = [FakeMailClient.message(uid: 3, subject: "其他")]
        }
        await h.list.load()
        #expect(h.list.mailbox["INBOX"]?.uidValidity == 2)

        switch choice {
        case .trash, .deleteForever:
            await h.actions.trash(row, in: h.list)
            if let model = h.actions.deletingForever { await h.actions.deleteForever(model, in: h.list) }
        case .move:
            h.actions.perform(.move, on: row, in: h.list)
            await h.actions.move(try #require(h.actions.moving), to: Self.course, in: h.list)
        case .flag: await h.actions.toggle(.flagged, row, in: h.list)
        case .read: await h.actions.toggle(.seen, row, in: h.list)
        }

        let other = try #require(await h.fake.folders["INBOX"]?.first?.summary)
        #expect(other.subject == "其他")
        #expect(!other.isSeen && !other.isFlagged && !other.isDeleted)
        #expect(await h.fake.folders[Self.course]?.isEmpty == true)
    }
}
#endif
