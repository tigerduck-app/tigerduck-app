import Foundation

/// A session asks the URL protocols of its configuration, where `refusingDemoRequests()` puts this
/// one first; `URLSession.shared` asks the ones `URLProtocol.registerClass` added.
nonisolated class DemoRequestRefusal: URLProtocol {
    class var signIns: SignInSeries { AccountSession.schoolSignIns }
    class var awaitsUpdate: Bool { APIVersionGate.blocksRequests }

    /// Requests fail here as offline now, so asking again cannot help.
    class var isRefusing: Bool { isOffline || awaitsUpdate }

    private class var isOffline: Bool { signIns.currentSignIn.isDemo || refusesEveryRequest }

    /// The debug build's `-debug.offline YES` launch switch, for screenshots: no request leaves the
    /// app, onboarding's included, so a page never shows what a server answered that day.
    private static var refusesEveryRequest: Bool {
        #if DEBUG
        AppUserDefaults.standard.bool(forKey: "debug.offline")
        #else
        false
        #endif
    }

    override class func canInit(with request: URLRequest) -> Bool {
        guard ["http", "https"].contains(request.url?.scheme?.lowercased()) else { return false }
        let asksForTheMinimum = APIVersionGate.isOurs(request.url) && request.url?.lastPathComponent == AppHomeFetch.path
        return isOffline || (awaitsUpdate && !asksForTheMinimum)
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }

    override func stopLoading() {}
}

nonisolated extension URLSessionConfiguration {
    func refusingDemoRequests(with refusal: DemoRequestRefusal.Type = DemoRequestRefusal.self) -> URLSessionConfiguration {
        protocolClasses = [refusal] + (protocolClasses ?? [])
        return self
    }
}
