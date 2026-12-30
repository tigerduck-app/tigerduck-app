#if os(iOS)
import BackgroundTasks
import Foundation
import Testing
@testable import TigerDuck

@MainActor
struct BackgroundRefreshTests {
    @Test func requestsTheRefreshTaskFifteenMinutesOut() {
        let now = Date(timeIntervalSince1970: 1_789_000_000)
        let request = BackgroundRefresh.makeRequest(now: now)
        #expect(request.identifier == "org.ntust.app.TigerDuck.mailRefresh")
        #expect(request.earliestBeginDate == now.addingTimeInterval(900))
    }

    @Test func foregroundChecksAreThrottledToOnceAMinute() {
        let now = Date(timeIntervalSince1970: 1_789_000_000)
        #expect(MailForegroundCheck.isDue(lastCheck: nil, now: now))
        #expect(!MailForegroundCheck.isDue(lastCheck: now.addingTimeInterval(-30), now: now))
        #expect(MailForegroundCheck.isDue(lastCheck: now.addingTimeInterval(-60), now: now))
    }

    @Test func theAppDeclaresTheBackgroundTask() {
        let identifiers = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String]
        let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String]
        #expect(identifiers?.contains(MailConstants.backgroundTaskIdentifier) == true)
        #expect(modes?.contains("fetch") == true)
    }

    @Test func mailWantsACheckWhileSignedInWithNotificationsOn() {
        let prefs = InMemoryMailPreferences()
        #expect(!MailChecker.wantsBackgroundCheck(of: prefs))
        prefs.studentID = "B10000000"
        #expect(MailChecker.wantsBackgroundCheck(of: prefs))
        prefs.authFailed = true
        #expect(!MailChecker.wantsBackgroundCheck(of: prefs))
        prefs.authFailed = false
        prefs.notificationsEnabled = false
        #expect(!MailChecker.wantsBackgroundCheck(of: prefs))
    }

    /// Before the first unlock after a restart, or in a process that started then and kept the
    /// empty copy, the preferences read as signed out, and a run that went by them would schedule
    /// no next one (https://github.com/tigerduck-app/tigerduck-app/issues/691).
    @Test func aRunWhileStoredDataDoesNotReadBackSchedulesTheNextAndChecksNothing() async {
        let steps = await steps(storedDataReadsBack: false, isWanted: false)
        #expect(steps == ["schedule"])
    }

    @Test func aRunSchedulesTheNextBeforeItChecksMailAndTheNotificationsPage() async {
        let wanted = await steps(storedDataReadsBack: true, isWanted: true)
        #expect(wanted.prefix(2) == ["permission", "schedule"])
        #expect(Set(wanted.dropFirst(2)) == ["mail", "inbox"])
        let unwanted = await steps(storedDataReadsBack: true, isWanted: false)
        #expect(!unwanted.contains("schedule"))
    }

    @Test(arguments: [(MailCheckOutcome.noNewMail, true), (.skippedSignedOut, true), (.failed(.unreachable), false)])
    func aRunEndsAsTheMailCheckDidOnceTheNotificationsPageWasChecked(outcome: MailCheckOutcome, succeeds: Bool) async {
        var isInboxChecked = false
        let succeeded = await BackgroundRefresh.refresh(
            storedDataReadsBack: { true }, readPermission: {}, isWanted: { false }, schedule: {},
            checkInbox: {
                try? await Task.sleep(for: .milliseconds(20))
                isInboxChecked = true
            },
            checkMail: { outcome }
        )
        #expect(succeeded == succeeds)
        #expect(isInboxChecked)
    }

    private func steps(storedDataReadsBack: Bool, isWanted: Bool) async -> [String] {
        var steps: [String] = []
        _ = await BackgroundRefresh.refresh(
            storedDataReadsBack: { storedDataReadsBack },
            readPermission: { steps.append("permission") },
            isWanted: { isWanted },
            schedule: { steps.append("schedule") },
            checkInbox: { steps.append("inbox") },
            checkMail: {
                steps.append("mail")
                return .skippedBusy
            }
        )
        return steps
    }

    @Test func bootstrapWiresHooksThatDoTheRightThing() async {
        let center = RecordingNotificationCenter()
        let account = MailAccountManager(
            prefs: InMemoryMailPreferences(),
            credentials: MailCredentialStore(storage: InMemoryMailSecretStorage()),
            cache: MailCache(directory: FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString, isDirectory: true)),
            clearCache: {}
        )
        SchoolMailBootstrap.install(account: account, notifier: MailNotifier(center: center))

        account.listeners.signedOut?()
        while center.removedAll < 1 { await Task.yield() }
        #expect(center.removedAll == 1)
        #expect(center.requests.isEmpty)

        account.listeners.authFailed?()
        while center.requests.isEmpty { await Task.yield() }
        #expect(center.requests.count == 1)
        #expect(center.removedAll == 1)

        account.listeners.notificationsDisabled?()
        while center.removedAll < 2 { await Task.yield() }
        #expect(center.removedAll == 2)
    }
}
#endif
