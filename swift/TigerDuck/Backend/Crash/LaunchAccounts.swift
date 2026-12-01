import Defaults
import Foundation
import os

/// The account each recent launch last held, by process id. MetricKit hands a crash over at a
/// later launch, and a crash ends its launch, so the crash belongs to that launch's last account.
nonisolated enum LaunchAccounts {
    struct Launch: Codable, Equatable, Defaults.Serializable {
        let pid: Int32
        let userId: String?
    }

    /// MetricKit hands a crash over at the next launch, so a few launches are enough.
    static let kept = 8

    private static let lock = OSAllocatedUnfairLock()

    static func note(accessToken: String?, pid: Int32 = ProcessInfo.processInfo.processIdentifier) {
        let launch = Launch(pid: pid, userId: CrashReport.userId(fromAccessToken: accessToken))
        lock.withLock {
            let launches = Defaults[.crashLaunchAccounts]
            guard launches.last != launch else { return }
            Defaults[.crashLaunchAccounts] = Array((launches.filter { $0.pid != pid } + [launch]).suffix(kept))
        }
    }

    static func forget() {
        lock.withLock { Defaults[.crashLaunchAccounts] = [] }
    }

    /// Nil for this launch's own id, which an earlier boot's crashed launch may have had.
    static func userId(ofLaunch pid: Int32, current: Int32 = ProcessInfo.processInfo.processIdentifier) -> String? {
        guard pid != current else { return nil }
        return lock.withLock { Defaults[.crashLaunchAccounts].last { $0.pid == pid }?.userId }
    }
}
