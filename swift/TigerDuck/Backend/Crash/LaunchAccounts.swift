import Defaults
import Foundation
import os

/// The account each recent launch last held, with its process id. MetricKit hands a crash over at
/// a later launch with the crashed process's id, and a crash ends its launch, so the crash belongs
/// to that launch's last account.
nonisolated enum LaunchAccounts {
    struct Launch: Codable, Equatable, Defaults.Serializable {
        let launch: UUID
        let pid: Int32
        let userId: String?
    }

    /// MetricKit hands a crash over at the next launch, so a few launches are enough.
    static let kept = 8
    static let thisLaunch = UUID()

    private static let lock = OSAllocatedUnfairLock()

    static func note(
        accessToken: String?, launch: UUID = thisLaunch, pid: Int32 = ProcessInfo.processInfo.processIdentifier
    ) {
        let entry = Launch(launch: launch, pid: pid, userId: CrashReport.userId(fromAccessToken: accessToken))
        lock.withLock {
            let launches = Defaults[.crashLaunchAccounts]
            guard launches.last != entry else { return }
            Defaults[.crashLaunchAccounts] = Array((launches.filter { $0.launch != launch } + [entry]).suffix(kept))
        }
    }

    static func forget() {
        lock.withLock { Defaults[.crashLaunchAccounts] = [] }
    }

    /// Nil unless exactly one earlier launch had this process id, since ids are reused.
    static func userId(ofLaunch pid: Int32, current: UUID = thisLaunch) -> String? {
        let launches = lock.withLock { Defaults[.crashLaunchAccounts] }.filter { $0.pid == pid && $0.launch != current }
        return launches.count == 1 ? launches[0].userId : nil
    }
}
