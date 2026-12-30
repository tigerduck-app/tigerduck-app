import BackgroundTasks
import Foundation

/// iOS holds one refresh request of an app at a time, so School Mail and the notifications page
/// share this one.
enum BackgroundRefresh {
    nonisolated static let earliestBegin: TimeInterval = 15 * 60
    /// Runs only once stored data reads back, so it may build an app the launch held back.
    static var checkInbox: () async -> Void = {}

    static var isWanted: Bool {
        !NotificationPermission.lastKnownDenied
            && (MailChecker.wantsBackgroundCheck(of: MailSettingsStore.shared) || InboxNotifier.wantsBackgroundCheck)
    }

    /// Must run before `application(_:didFinishLaunchingWithOptions:)` returns.
    nonisolated static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: MailConstants.backgroundTaskIdentifier, using: nil) { task in
            guard let refresh = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            handle(refresh)
        }
    }

    /// iOS expects the next refresh to be requested as the app leaves the foreground, and can
    /// suspend it before an `await` returns, so this decides at once from the last permission read.
    static func update() {
        if isWanted {
            schedule()
        } else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: MailConstants.backgroundTaskIdentifier)
        }
    }

    static func makeRequest(now: Date = Date()) -> BGAppRefreshTaskRequest {
        let request = BGAppRefreshTaskRequest(identifier: MailConstants.backgroundTaskIdentifier)
        request.earliestBeginDate = now.addingTimeInterval(earliestBegin)
        return request
    }

    /// Replaces any pending request. Fails silently where refresh is unavailable
    /// (simulator, Low Power Mode, the user switched Background App Refresh off).
    private static func schedule() {
        try? BGTaskScheduler.shared.submit(makeRequest())
    }

    private nonisolated static func handle(_ task: BGAppRefreshTask) {
        let completion = TaskCompletion(task: task)
        let work = Task { completion.finish(success: await refresh()) }
        task.expirationHandler = {
            work.cancel()
            completion.finish(success: false)
        }
    }

    /// While stored data does not read back, as before the first unlock after a restart or in a
    /// process that started then, the preferences read as signed out and a check would schedule
    /// no next one, so it only schedules it
    /// (https://github.com/tigerduck-app/tigerduck-app/issues/691).
    static func refresh(
        storedDataReadsBack: () -> Bool = { FirstUnlock.storedDataReadsBack() },
        readPermission: () async -> Void = { _ = await NotificationPermission.isDenied() },
        isWanted: () -> Bool = { isWanted },
        schedule: () -> Void = { schedule() },
        checkInbox: @escaping () async -> Void = { await checkInbox() },
        checkMail: () async -> MailCheckOutcome = { await MailChecker.shared.check() }
    ) async -> Bool {
        guard storedDataReadsBack() else {
            schedule()
            return false
        }
        await readPermission()
        if isWanted() { schedule() }
        async let inbox: Void = checkInbox()
        let outcome = await checkMail()
        await inbox
        return outcome.isSuccess
    }

    private nonisolated final class TaskCompletion: @unchecked Sendable {
        private let lock = NSLock()
        private let task: BGAppRefreshTask
        private var finished = false

        init(task: BGAppRefreshTask) { self.task = task }

        func finish(success: Bool) {
            lock.withLock {
                guard !finished else { return }
                finished = true
                task.setTaskCompleted(success: success)
            }
        }
    }
}
