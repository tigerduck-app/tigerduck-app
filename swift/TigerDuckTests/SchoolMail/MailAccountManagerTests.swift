#if os(iOS)
import Foundation
import SwiftUI
import Testing
@testable import TigerDuck

@MainActor
struct MailAccountManagerTests {
    final class Hooks {
        var signedIn = 0, signedOut = 0, authFailed = 0, enabled = 0, disabled = 0
        var demoFlags: [Bool] = []
    }

    struct Harness {
        let manager: MailAccountManager
        let prefs: InMemoryMailPreferences
        let secrets: InMemoryMailSecretStorage
        let cache: MailCache
        let fake: FakeMailClient
        let hooks: Hooks
    }

    static func harness(prefs: InMemoryMailPreferences = InMemoryMailPreferences(), schoolIsDemo: Bool = false) -> Harness {
        let secrets = InMemoryMailSecretStorage()
        let cache = SchoolMailTestDoubles.temporaryCache()
        let fake = FakeMailClient(folders: [
            "INBOX": [FakeMailClient.message(uid: 1), FakeMailClient.message(uid: 2), FakeMailClient.message(uid: 3)],
            MailFolderRole.sent.imapName: [FakeMailClient.message(uid: 1, from: "b10000000@mail.ntust.edu.tw", name: "王大明")],
        ])
        let hooks = Hooks()
        let manager = MailAccountManager(
            prefs: prefs,
            credentials: MailCredentialStore(storage: secrets),
            cache: cache,
            isDemoLogin: { id, password in id == "B99999999" && password == "tigerduck-review" },
            makeClient: { demo in
                hooks.demoFlags.append(demo)
                return fake
            },
            schoolIsDemo: { schoolIsDemo }
        )
        manager.listeners.signedIn = { hooks.signedIn += 1 }
        manager.listeners.signedOut = { hooks.signedOut += 1 }
        manager.listeners.authFailed = { hooks.authFailed += 1 }
        manager.listeners.notificationsEnabled = { hooks.enabled += 1 }
        manager.listeners.notificationsDisabled = { hooks.disabled += 1 }
        return Harness(manager: manager, prefs: prefs, secrets: secrets, cache: cache, fake: fake, hooks: hooks)
    }

    @Test(arguments: [("B10000000", 1), ("b10000000@mail.ntust.edu.tw", 1), ("B10000001", 0)])
    func readMarksThatWaitStayWithTheirStudent(signsInAgainAs id: String, waiting: Int) async {
        let h = Self.harness()
        await h.manager.login(studentID: "B10000000", password: "pw")
        MailSeenQueue(prefs: h.prefs).mark(true, folder: "INBOX", uidValidity: 1, uids: [2],
                                           for: h.manager.session.signIns.currentSignIn)
        h.manager.handleAuthFailure(for: h.manager.session.signIns.currentSignIn)
        await h.manager.login(studentID: id, password: "new")
        #expect(h.prefs.seenMarks.count == waiting)
    }

    @Test func anotherStudentWhoSignsInReplacesTheFirst() async {
        let h = Self.harness()
        await h.manager.login(studentID: "B10000000", password: "pw")
        h.cache.savePage(MailFolderPage(folder: "INBOX", uidValidity: 1, messageCount: 1,
                                        summaries: [FakeMailClient.message(uid: 1).summary], oldestLoadedSequence: nil))
        #expect(h.prefs.displayName == "王大明")

        await h.fake.update { $0.loginError = .authenticationFailed }
        await h.manager.login(studentID: "B10000001", password: "wrong")
        #expect(h.manager.studentID == "B10000000")
        #expect(h.hooks.signedOut == 0)
        #expect(h.cache.loadPage(folder: "INBOX") != nil)

        await h.fake.update { $0.loginError = nil }
        await h.manager.login(studentID: "B10000001", password: "right")
        #expect(h.manager.studentID == "B10000001")
        #expect(h.hooks.signedOut == 1)
        #expect(h.cache.loadPage(folder: "INBOX") == nil)
        #expect(h.prefs.displayName == nil)
        #expect(MailCredentialStore(storage: h.secrets).password() == "right")
    }

    @Test func theAuthFailedBannerStaysClosedUntilTheNextFailure() async {
        let h = Self.harness()
        await h.manager.login(studentID: "B10000000", password: "pw")
        h.manager.handleAuthFailure(for: h.manager.session.signIns.currentSignIn)
        #expect(h.manager.showsAuthFailedBanner)
        h.manager.authBannerDismissed = true
        #expect(!h.manager.showsAuthFailedBanner)
        await h.manager.login(studentID: "B10000000", password: "pw")
        #expect(!h.manager.showsAuthFailedBanner)
        h.manager.handleAuthFailure(for: h.manager.session.signIns.currentSignIn)
        #expect(h.manager.showsAuthFailedBanner)
    }

    @Test func aRejectedPasswordOfAnEndedSignInIsNotRecorded() async {
        let h = Self.harness()
        await h.manager.login(studentID: "B10000000", password: "pw")
        let signIn = h.manager.session.signIns.currentSignIn
        h.manager.session.endSignIn()
        h.manager.handleAuthFailure(for: signIn)
        #expect(!h.prefs.authFailed)
        #expect(!h.manager.showsAuthFailedBanner)
        #expect(h.hooks.authFailed == 0)
    }

    @Test func aSuccessfulLoginStoresEverythingAndSetsTheBaseline() async {
        let h = Self.harness()
        await h.manager.login(studentID: " b10000000 ", password: "pw")
        #expect(h.manager.studentID == "B10000000")
        #expect(h.manager.isLoggedIn)
        #expect(h.prefs.studentID == "B10000000")
        #expect(h.secrets.load(forKey: MailCredentialStore.passwordKey) == "pw")
        #expect(h.prefs.inboxUIDValidity == 1)
        #expect(h.prefs.inboxNextUID == 4)
        #expect(h.manager.displayName == "王大明")
        #expect(h.hooks.signedIn == 1)
        #expect(h.hooks.demoFlags == [false])
        #expect(await h.fake.calls.last == "logout")
    }

    @Test func aFailedLoginStoresNothing() async {
        let h = Self.harness()
        await h.fake.update { $0.loginError = .authenticationFailed }
        await h.manager.login(studentID: "B10000000", password: "wrong")
        #expect(h.manager.loginError == .credentials)
        #expect(!h.manager.isLoggedIn)
        #expect(h.prefs.studentID == nil)
        #expect(h.secrets.load(forKey: MailCredentialStore.passwordKey) == nil)
        #expect(h.hooks.signedIn == 0)
    }

    @Test(arguments: [
        (MailClientError.unreachable, MailAccountManager.LoginError.network),
        (.certificateRejected, .certificate),
        (.serverBusy, .busy),
        (.protocolError("x"), .generic),
    ])
    func loginErrorsHaveTheirOwnMessages(error: MailClientError, expected: MailAccountManager.LoginError) async {
        let h = Self.harness()
        await h.fake.update { $0.loginError = error }
        await h.manager.login(studentID: "B10000000", password: "pw")
        #expect(h.manager.loginError == expected)
    }

    @Test func demoCredentialsSelectTheDemoClient() async {
        let h = Self.harness()
        await h.manager.login(studentID: "B99999999", password: "tigerduck-review")
        #expect(h.hooks.demoFlags == [true])
        #expect(h.prefs.demoActive)
    }

    @Test func anExistingDisplayNameIsKept() async {
        let prefs = InMemoryMailPreferences()
        prefs.displayName = "Da-Ming"
        let h = Self.harness(prefs: prefs)
        await h.manager.login(studentID: "B10000000", password: "pw")
        #expect(h.manager.displayName == "Da-Ming")
    }

    @Test func aRejectedPasswordMarksAuthFailureOnce() async {
        let h = Self.harness()
        await h.manager.login(studentID: "B10000000", password: "pw")
        await h.fake.update { $0.acceptedPassword = "changed" }
        await #expect(throws: MailClientError.authenticationFailed) { _ = try await h.manager.openSession() }
        let loginCallsAfterFirstRejection = await h.fake.calls.filter { $0.hasPrefix("login") }.count
        await #expect(throws: MailClientError.authenticationFailed) { _ = try await h.manager.openSession() }
        #expect(h.manager.authFailed)
        #expect(h.prefs.authFailed)
        #expect(h.hooks.authFailed == 1)
        #expect(await h.fake.calls.filter { $0.hasPrefix("login") }.count == loginCallsAfterFirstRejection)
    }

    @Test func aSuccessfulLoginAfterAnAuthFailureLetsOpenSessionLogInAgain() async throws {
        let h = Self.harness()
        await h.manager.login(studentID: "B10000000", password: "pw")
        await h.fake.update { $0.acceptedPassword = "changed" }
        await #expect(throws: MailClientError.authenticationFailed) { _ = try await h.manager.openSession() }
        #expect(h.manager.authFailed)
        let loginCallsAfterRejection = await h.fake.calls.filter { $0.hasPrefix("login") }.count

        await h.fake.update { $0.acceptedPassword = nil }
        await h.manager.login(studentID: "B10000000", password: "changed")
        #expect(!h.manager.authFailed)
        #expect(!h.prefs.authFailed)

        let client = try await h.manager.openSession()
        await client.logout()
        #expect(await h.fake.calls.filter { $0.hasPrefix("login") }.count > loginCallsAfterRejection)
    }

    @Test func aMissingPasswordIsNotAnAuthFailure() async {
        let prefs = InMemoryMailPreferences()
        prefs.studentID = "B10000000"
        let h = Self.harness(prefs: prefs)
        await #expect(throws: MailClientError.protocolError("credentials unavailable")) { _ = try await h.manager.openSession() }
        #expect(!h.manager.authFailed)
    }

    @Test func aRejectionThatLandsAfterASignOutMarksNoAccountAsFailed() async throws {
        let prefs = InMemoryMailPreferences()
        prefs.studentID = "B10000000"
        let h = Self.harness(prefs: prefs)
        try MailCredentialStore(storage: h.secrets).savePassword("pw", for: testSignIn)
        await h.fake.update { $0.acceptedPassword = "changed" }
        await h.fake.hold("login")
        let session = Task { try await h.manager.openSession() }
        await h.fake.waitForArrival("login")

        h.manager.logout()
        await h.fake.release("login")
        await #expect(throws: MailClientError.authenticationFailed) { _ = try await session.value }

        #expect(!h.manager.authFailed)
        #expect(!h.prefs.authFailed)
        #expect(h.hooks.authFailed == 0)
    }

    @Test func aRejectionOfTheReplacedPasswordLeavesTheNextSignInAlone() async throws {
        let prefs = InMemoryMailPreferences()
        prefs.studentID = "B10000000"
        let secrets = InMemoryMailSecretStorage()
        try MailCredentialStore(storage: secrets).savePassword("old", for: testSignIn)
        let stale = FakeMailClient()
        await stale.update { $0.acceptedPassword = "new" }
        await stale.hold("login")
        let fresh = FakeMailClient(folders: ["INBOX": [FakeMailClient.message(uid: 1)]])
        var clients: [FakeMailClient] = [stale, fresh]
        let manager = MailAccountManager(
            prefs: prefs,
            credentials: MailCredentialStore(storage: secrets),
            cache: SchoolMailTestDoubles.temporaryCache(),
            isDemoLogin: { _, _ in false },
            makeClient: { _ in clients.removeFirst() }
        )
        let session = Task { try await manager.openSession() }
        await stale.waitForArrival("login")

        await manager.login(studentID: "B10000001", password: "new")
        #expect(manager.studentID == "B10000001")
        await stale.release("login")
        await #expect(throws: MailClientError.authenticationFailed) { _ = try await session.value }

        #expect(!manager.authFailed)
        #expect(!prefs.authFailed)
    }

    @Test func logoutClearsEverything() async throws {
        let h = Self.harness()
        await h.manager.login(studentID: "B10000000", password: "pw")
        h.cache.savePage(MailFolderPage(folder: "INBOX", uidValidity: 1, messageCount: 0, summaries: [], oldestLoadedSequence: nil))
        h.manager.logout()
        await h.manager.pendingCacheClear?.value
        #expect(!h.manager.isLoggedIn)
        #expect(h.manager.displayName == nil)
        #expect(h.secrets.load(forKey: MailCredentialStore.passwordKey) == nil)
        #expect(h.prefs.studentID == nil)
        #expect(h.prefs.inboxNextUID == nil)
        #expect(h.cache.loadPage(folder: "INBOX") == nil)
        #expect(h.hooks.signedOut == 1)
    }

    @Test func signingOutClearsTheAuthFailureLockoutTogetherWithThePasswordItApplied() async {
        let h = Self.harness()
        await h.manager.login(studentID: "B10000000", password: "pw")
        await h.fake.update { $0.acceptedPassword = "changed" }
        await #expect(throws: MailClientError.authenticationFailed) { _ = try await h.manager.openSession() }
        #expect(h.manager.authFailed)

        h.manager.logout()
        await h.manager.pendingCacheClear?.value

        #expect(!h.manager.authFailed)
        #expect(!h.prefs.authFailed)
        #expect(h.secrets.load(forKey: MailCredentialStore.passwordKey) == nil)
        #expect(h.prefs.studentID == nil)
        await #expect(throws: MailClientError.protocolError("credentials unavailable")) {
            _ = try await h.manager.openSession()
        }
    }

    @Test func loginWaitsForAPendingLogoutClearBeforeWritingNewSessionState() async {
        let secrets = InMemoryMailSecretStorage()
        let cache = SchoolMailTestDoubles.temporaryCache()
        let prefs = InMemoryMailPreferences()
        let fake = FakeMailClient(folders: ["INBOX": [FakeMailClient.message(uid: 1)]])
        let recorder = CacheClearOrderRecorder()
        let manager = MailAccountManager(
            prefs: prefs,
            credentials: MailCredentialStore(storage: secrets),
            cache: cache,
            isDemoLogin: { _, _ in false },
            makeClient: { _ in fake },
            clearCache: {
                await recorder.record("clearStart")
                try? await Task.sleep(for: .milliseconds(30))
                cache.clearAll()
                await recorder.record("clearEnd")
            }
        )

        manager.logout()
        await manager.login(studentID: "B10000000", password: "pw")
        await recorder.record("loginDone")

        #expect(await recorder.events == ["clearStart", "clearEnd", "loginDone"])
        #expect(prefs.studentID == "B10000000")
    }

    @Test func aSignOutWhileLoginIsInFlightIsNotUndoneWhenItResumes() async {
        let h = Self.harness()
        await h.fake.hold("status")
        let login = Task { await h.manager.login(studentID: "B10000000", password: "pw") }
        await h.fake.waitForArrival("status")

        h.manager.logout()
        await h.fake.release("status")
        await login.value
        await h.manager.pendingCacheClear?.value

        #expect(!h.manager.isLoggedIn)
        #expect(h.manager.studentID == nil)
        #expect(h.manager.displayName == nil)
        #expect(h.prefs.studentID == nil)
        #expect(h.prefs.inboxUIDValidity == nil)
        #expect(h.prefs.inboxNextUID == nil)
        #expect(h.secrets.load(forKey: MailCredentialStore.passwordKey) == nil)
        #expect(h.hooks.signedIn == 0)
        #expect(h.hooks.signedOut == 1)
    }

    @Test func aSignOutDuringTheLoginRoundTripLeavesNoStoredPassword() async {
        let h = Self.harness()
        await h.fake.hold("login")
        let login = Task { await h.manager.login(studentID: "B10000000", password: "pw") }
        await h.fake.waitForArrival("login")

        h.manager.logout()
        await h.fake.release("login")
        await login.value
        await h.manager.pendingCacheClear?.value

        #expect(h.secrets.load(forKey: MailCredentialStore.passwordKey) == nil)
        #expect(!h.manager.isLoggedIn)
        #expect(h.prefs.studentID == nil)
        #expect(h.hooks.signedIn == 0)
        #expect(await h.fake.calls == ["login B10000000", "logout"])
    }

    @Test func aSignOutWhileAMailboxOpensCallsItsLoginOff() async {
        let h = Self.harness()
        await h.manager.login(studentID: "B10000000", password: "pw")
        await h.fake.holdNext("login")
        let session = Task { try await h.manager.openSession() }
        await h.fake.waitForArrival("login")
        #expect(h.manager.logins.underWay == 1)

        h.manager.logout()
        await h.fake.release("login")
        await #expect(throws: (any Error).self) { _ = try await session.value }
        #expect(h.manager.logins == MailLogins())
        #expect(await h.fake.loginsCalledOff == 1)
    }

    @Test func aLoginWhoseAnswerWasLostIsRememberedUntilOneIsAnswered() async throws {
        let h = Self.harness()
        await h.manager.login(studentID: "B10000000", password: "pw")
        h.manager.noteLostSignIn()
        await h.fake.update { $0.loginError = .unreachable }
        await #expect(throws: MailClientError.unreachable) { _ = try await h.manager.openSession() }
        #expect(h.manager.logins == MailLogins(lastWentUnanswered: true))

        await h.fake.update { $0.loginError = nil }
        _ = try await h.manager.openSession()
        #expect(h.manager.logins == MailLogins())

        h.manager.noteLostSignIn()
        await h.manager.login(studentID: "B10000000", password: "pw")
        #expect(!h.manager.logins.lastWentUnanswered)
    }

    @Test func aSignOutDuringTheWaitForAPendingWipeKeepsThatWipeAwaitable() async {
        let prefs = InMemoryMailPreferences()
        let clear = ParkedCacheClear()
        let manager = Self.manager(prefs: prefs, clearCache: { await clear.run() })

        manager.logout()
        let login = Task { await manager.login(studentID: "B10000000", password: "pw") }
        while !manager.isLoggingIn { await Task.yield() }

        manager.logout()
        await clear.open()
        await login.value

        #expect(!manager.isLoggedIn)
        #expect(manager.pendingCacheClear != nil)
        await manager.pendingCacheClear?.value
        #expect(await clear.started == 2)
    }

    @Test func theNotificationToggleCallsItsHooksOnlyWhenSignedIn() async {
        let h = Self.harness()
        let isOn = MailNotificationSettingsView.notificationsBinding(for: h.manager)
        isOn.wrappedValue = false
        #expect(h.hooks.disabled == 0)
        await h.manager.login(studentID: "B10000000", password: "pw")
        isOn.wrappedValue = true
        isOn.wrappedValue = false
        #expect(h.hooks.enabled == 1)
        #expect(h.hooks.disabled == 1)
        #expect(h.prefs.notificationsEnabled == false)
    }

    @Test func theBundledDemoMailboxWorksOffline() async throws {
        let fixture = try #require(MailDemoFixture.load(from: .main, in: .en))
        let demo = DemoMailClient(fixture: fixture)
        await #expect(throws: MailClientError.authenticationFailed) {
            try await demo.login(studentID: fixture.studentId, password: fixture.password + "x")
        }
        try await demo.login(studentID: fixture.studentId.lowercased(), password: fixture.password)
        let page = try await demo.page(folder: "INBOX", olderThanSequence: nil, pageSize: 50)
        let inbox = try #require(fixture.folders["INBOX"])
        #expect(page.summaries.map(\.uid) == inbox.map(\.uid).reversed())
        let baitUID = try #require(inbox.first { $0.fromAddress.hasSuffix("@ntust-mail-verify.example") }?.uid)
        let pdfUID = try #require(inbox.first { $0.attachments.first?.contentType == "application/pdf" }?.uid)
        let bait = try await demo.detail(folder: "INBOX", uid: baitUID, expectedUIDValidity: page.uidValidity)
        #expect(bait.htmlBody?.contains("ntust-mail-verify.example") == true)
        let withAttachment = try await demo.detail(folder: "INBOX", uid: pdfUID, expectedUIDValidity: page.uidValidity)
        let part = try #require(withAttachment.attachments.first)
        let pdf = try await demo.attachment(folder: "INBOX", uid: pdfUID, part: part, expectedUIDValidity: page.uidValidity)
        #expect(pdf.starts(with: Data("%PDF-".utf8)))
        #expect(pdf.count == part.size)
        let drafts = try await demo.page(folder: MailFolderRole.drafts.imapName, olderThanSequence: nil, pageSize: 50)
        let sent = try await demo.page(folder: MailFolderRole.sent.imapName, olderThanSequence: nil, pageSize: 50)
        #expect(!drafts.summaries.isEmpty)
        #expect(!sent.summaries.isEmpty)
        #expect(!(try await demo.rawSource(folder: "INBOX", uid: baitUID, expectedUIDValidity: nil)).isEmpty)
    }

    @Test func aDemoAttachmentWithoutContentIsUnreachable() async throws {
        let entry = MailDemoFixture.Entry(
            uid: 1, fromName: nil, fromAddress: "a@mail.ntust.edu.tw", to: [], subject: "", date: Date(), seen: false,
            text: "", html: nil,
            attachments: [MailDemoFixture.Attachment(filename: "a.pdf", contentType: "application/pdf", size: 1)]
        )
        let demo = DemoMailClient(fixture: MailDemoFixture(studentId: "B99999999", password: "pw", uidValidity: 1,
                                                           folders: ["INBOX": [entry]]))
        let detail = try await demo.detail(folder: "INBOX", uid: 1, expectedUIDValidity: 1)
        let part = try #require(detail.attachments.first)
        await #expect(throws: MailClientError.unreachable) {
            try await demo.attachment(folder: "INBOX", uid: 1, part: part, expectedUIDValidity: 1)
        }
    }

    @Test func aRealMailboxStaysClosedWhileTheSchoolAccountIsTheDemo() async {
        let h = Self.harness(schoolIsDemo: true)

        await h.manager.login(studentID: "B10000000", password: "pw")

        #expect(h.hooks.demoFlags.isEmpty)
        #expect(h.manager.loginError == .network)
        #expect(!h.manager.isLoggedIn)
    }

    @Test func anInterruptedSignOutCacheWipeIsFinishedAtTheNextLaunch() async {
        let prefs = InMemoryMailPreferences()
        let cleared = Counter()

        let first = Self.manager(prefs: prefs, clearCache: { await cleared.increment() })
        first.logout()
        while prefs.cacheWipePending { await Task.yield() }
        #expect(await cleared.value == 1)

        let quiet = Self.manager(prefs: prefs, clearCache: { await cleared.increment() })
        quiet.resumeInterruptedCacheWipe()
        #expect(await cleared.value == 1)

        prefs.cacheWipePending = true
        let second = Self.manager(prefs: prefs, clearCache: { await cleared.increment() })
        second.resumeInterruptedCacheWipe()
        while prefs.cacheWipePending { await Task.yield() }
        #expect(await cleared.value == 2)
    }

    @Test func resettingPreferencesLeavesAPendingWipeMarkerAlone() {
        let prefs = InMemoryMailPreferences()
        prefs.cacheWipePending = true
        prefs.reset()
        #expect(prefs.cacheWipePending)
    }

    private static func manager(prefs: InMemoryMailPreferences,
                                clearCache: @escaping @Sendable () async -> Void) -> MailAccountManager {
        MailAccountManager(
            prefs: prefs,
            credentials: MailCredentialStore(storage: InMemoryMailSecretStorage()),
            cache: SchoolMailTestDoubles.temporaryCache(),
            isDemoLogin: { _, _ in false },
            makeClient: { _ in FakeMailClient() },
            clearCache: clearCache
        )
    }

    @Test func everySignOutIsAnnouncedOnce() async {
        let center = NotificationCenter()
        let manager = MailAccountManager(
            prefs: InMemoryMailPreferences(),
            credentials: MailCredentialStore(storage: InMemoryMailSecretStorage()),
            cache: SchoolMailTestDoubles.temporaryCache(),
            signOutEvents: center
        )
        var events = 0
        let token = center.addObserver(forName: MailAccountManager.didSignOut, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated { events += 1 }
        }
        defer { center.removeObserver(token) }
        manager.logout()
        #expect(events == 1)
        manager.logout()
        #expect(events == 2)
    }
}

private actor CacheClearOrderRecorder {
    private(set) var events: [String] = []
    func record(_ event: String) { events.append(event) }
}

private actor ParkedCacheClear {
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var isOpen = false
    private(set) var started = 0

    func run() async {
        started += 1
        guard !isOpen else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        for waiter in waiters { waiter.resume() }
        waiters.removeAll()
    }
}
#endif
