import Foundation

nonisolated enum SchoolSessions {
    static let requestTimeout: TimeInterval = 15
    static let resourceTimeout: TimeInterval = 60

    static func pinned(_ configuration: URLSessionConfiguration) -> URLSession {
        configuration.protocolClasses = [PausedHostAnswer.self] + (configuration.protocolClasses ?? [])
        return URLSession(
            configuration: configuration.refusingDemoRequests(), delegate: TLSPinningDelegate.shared, delegateQueue: nil
        )
    }
}
