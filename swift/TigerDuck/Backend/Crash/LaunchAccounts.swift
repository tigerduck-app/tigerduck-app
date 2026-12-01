import Defaults
import Foundation
import os

/// The account each recent launch last held, with its process id. MetricKit hands a crash over at
/// a later launch with the crashed process's id, and a crash ends its launch, so the crash belongs
/// to that launch's last account.
nonisolated enum LaunchAccounts {
    struct Launch: Codable, Equatable, Defaults.Serializable {
        let launch: UUID
        let started: Date
        let pid: Int32
        let userId: String?
    }

    /// MetricKit can hand a crash over in the background of a later launch, not only the next one.
    static let kept = 8
    static let thisLaunch = UUID()
    static let thisLaunchStarted = Date()

    private static let lock = OSAllocatedUnfairLock()

    static func note(
        accessToken: String?, launch: UUID = thisLaunch, started: Date = thisLaunchStarted,
        pid: Int32 = ProcessInfo.processInfo.processIdentifier
    ) {
        let entry = Launch(launch: launch, started: started, pid: pid, userId: CrashReport.userId(fromAccessToken: accessToken))
        lock.withLock {
            let launches = Defaults[.crashLaunchAccounts]
            guard launches.last != entry else { return }
            Defaults[.crashLaunchAccounts] = Array((launches.filter { $0.launch != launch } + [entry]).suffix(kept))
        }
    }

    static func forget() {
        lock.withLock { Defaults[.crashLaunchAccounts] = [] }
    }

    /// Nil unless the kept launches reach back to the crash and exactly one other launch had this
    /// process id, since ids are reused.
    static func userId(ofLaunch pid: Int32, crashedAfter begin: Date, current: UUID = thisLaunch) -> String? {
        let launches = lock.withLock { Defaults[.crashLaunchAccounts] }
        guard let oldest = launches.map(\.started).min(), oldest <= begin else { return nil }
        let matches = launches.filter { $0.pid == pid && $0.launch != current }
        return matches.count == 1 ? matches[0].userId : nil
    }
}
