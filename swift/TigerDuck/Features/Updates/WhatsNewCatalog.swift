import SwiftUI

enum WhatsNewCatalog {
    static let releases: [String: [WhatsNewPage]] = {
        #if os(iOS)
        return [
            "4.2.0": [.penPals, .penPalSharing],
        ]
        #else
        return [:]
        #endif
    }()
}
