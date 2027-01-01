import Foundation

enum UpdateSource { case appStore, testFlight }

struct PendingUpdate: Equatable {
    let latestVersion: String
    let url: URL
    let source: UpdateSource

    var message: String {
        switch source {
        case .appStore: String(format: NSLocalizedString("update_available_message", comment: ""), latestVersion)
        case .testFlight: latestVersion
        }
    }
}

enum ManualCheckResult: Equatable {
    case upToDate
    case offered(PendingUpdate)
    case failed(UpdateSource)

    var title: String {
        switch self {
        case .upToDate: String(localized: "update_up_to_date_title")
        case .offered: String(localized: "update_available_title")
        case .failed: String(localized: "update_check_failed_title")
        }
    }

    var message: String {
        switch self {
        case .upToDate: String(format: NSLocalizedString("update_up_to_date_message", comment: ""), AppConstants.appName)
        case .offered(let pending): pending.message
        case .failed(.appStore): String(localized: "update_check_failed_message")
        case .failed(.testFlight): ""
        }
    }
}
