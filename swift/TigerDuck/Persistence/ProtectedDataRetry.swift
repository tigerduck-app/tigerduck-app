import Foundation
#if os(iOS)
import UIKit
#endif

/// Runs `work` once, the next time a file the locked phone keeps closed may open: unlocking
/// resumes this process rather than launching again. Both notifications are watched, as a resumed
/// process can miss the first.
enum ProtectedDataRetry {
    static func once(center: NotificationCenter = .default, _ work: @escaping () -> Void) {
        #if os(iOS)
        let waiting = Waiting()
        waiting.observers = [
            UIApplication.protectedDataDidBecomeAvailableNotification,
            UIApplication.didBecomeActiveNotification,
        ].map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    guard !waiting.observers.isEmpty else { return }
                    waiting.observers.forEach(center.removeObserver)
                    waiting.observers = []
                    work()
                }
            }
        }
        #endif
    }

    private final class Waiting {
        var observers: [any NSObjectProtocol] = []
    }
}
