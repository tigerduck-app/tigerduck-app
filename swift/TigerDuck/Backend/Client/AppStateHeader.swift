#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// The backend leaves a request that carries `background` here out of the students it counts
/// as active, and counts one without the header, as every build before it sent.
nonisolated enum AppStateHeader {
    static let name = "TigerDuck-App-State"
    static let background = "background"

    @MainActor static var isInBackground: Bool {
        #if os(iOS)
        UIApplication.shared.applicationState == .background
        #elseif os(macOS)
        !NSApplication.shared.isActive
        #endif
    }
}
