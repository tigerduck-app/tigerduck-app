import Foundation

/// Stops a redirect that follows the end of the sign-in or holds a credential other than the
/// request's own key, and with `staysOnFiles` one off the site's file paths; a POST with the token
/// also follows `CredentialPost`'s rules. TLS challenges go to the pinning delegate, as the
/// session's would.
nonisolated final class MoodleFileRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    private let siteURL: URL
    private let posts: Bool
    private let key: String?
    private let staysOnFiles: Bool
    private let mayFollow: (@Sendable (URL) -> Bool)?
    private let isCurrent: @Sendable () -> Bool

    init(request: URLRequest, siteURL: URL, staysOnFiles: Bool, mayFollow: (@Sendable (URL) -> Bool)? = nil, isCurrent: @escaping @Sendable () -> Bool) {
        self.siteURL = siteURL
        posts = request.httpMethod == "POST"
        key = Self.accessKey(of: request)
        self.staysOnFiles = staysOnFiles
        self.mayFollow = mayFollow
        self.isCurrent = isCurrent
    }

    private func follows(_ url: URL) -> Bool {
        guard !holdsStrayKey(url), mayFollow?(url) != false else { return false }
        if staysOnFiles { return MoodleFileTransfer.isFileHop(url, siteURL: siteURL, posts: posts) }
        return !(MoodleFileTransfer.isSiteOrigin(url, siteURL: siteURL) && MoodleFileTransfer.carriesCredential(url))
    }

    /// The private access key in the path of a request `MoodleFileTransfer.downloadRequest` built.
    private static func accessKey(of request: URLRequest) -> String? {
        let script = MoodleFileTransfer.keyedScript
        guard let path = request.url?.path, path.hasPrefix(script) else { return nil }
        return path.dropFirst(script.count).split(separator: "/", maxSplits: 1).first.map(String.init)
    }

    /// Whether `url` holds a private access key anywhere but where the request had its own.
    private func holdsStrayKey(_ url: URL) -> Bool {
        let script = MoodleFileTransfer.keyedScript
        var rest = url.absoluteString
        if let key, MoodleFileTransfer.isSiteOrigin(url, siteURL: siteURL), url.path.hasPrefix("\(script)\(key)/"),
           let own = rest.range(of: "\(script)\(key)/") {
            rest.removeSubrange(own)
        }
        return MoodleCredentialScrub.decodedForms(rest).contains { form in
            [script, key].compactMap(\.self).contains { form.range(of: $0, options: .caseInsensitive) != nil }
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard isCurrent(), let url = request.url, follows(url) else {
            completionHandler(nil)
            return
        }
        completionHandler(posts ? CredentialPost.request(following: response, proposed: request) : request)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        TLSPinningDelegate.shared.urlSession(session, didReceive: challenge, completionHandler: completionHandler)
    }
}
