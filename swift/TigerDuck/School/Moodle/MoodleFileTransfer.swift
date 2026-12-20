import Foundation
import ImageIO

nonisolated enum MoodleFileTransfer {
    /// A GET under `tokenpluginfile.php` with the private access key, as the Moodle app downloads
    /// files, or without the key a POST to the web service path with the token in the form, which
    /// `pluginfile.php` reads as it reads the query and access logs do not keep.
    static func downloadRequest(
        for fileURL: URL,
        accessKey: String?,
        token: String,
        siteURL: URL = AppConstants.moodleBaseURL
    ) -> URLRequest? {
        guard isFileSource(fileURL, siteURL: siteURL),
              var components = URLComponents(url: fileURL, resolvingAgainstBaseURL: false) else { return nil }
        let path = components.percentEncodedPath
        guard let script = fileScripts.first(where: { path.hasPrefix($0) }) else { return nil }
        let rest = path.dropFirst(script.count)
        let items = (components.queryItems ?? []).filter { !MoodleCredentialScrub.isCredentialName($0.name) }
        let key = accessKey?.addingPercentEncoding(withAllowedCharacters: .alphanumerics).flatMap { $0.isEmpty ? nil : $0 }
        components.percentEncodedPath = key.map { "/tokenpluginfile.php/\($0)/\(rest)" } ?? "/webservice/pluginfile.php/\(rest)"
        components.queryItems = items.isEmpty ? nil : items
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        if key == nil {
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = MoodleWebserviceClient.formCarrying(token: token, as: "token")
        }
        return request
    }

    static func redirectGuard(for request: URLRequest) -> CredentialPostDelegate? {
        request.httpMethod == "POST" ? CredentialPostDelegate() : nil
    }

    static let inlineImageByteLimit = 10 * 1024 * 1024
    static let inlineImagePixelLimit = 4096

    /// An image a teacher placed in course page text, at most `maxPixelSize` on its long side. Every
    /// redirect must stay on the site's origin under a file path, and the temporary file goes once
    /// the image is decoded. Nothing is sent, and no redirect followed, once `isCurrent` is false.
    static func inlineImage(
        from source: URL,
        maxPixelSize: Int,
        accessKey: String?,
        token: String,
        isCurrent: @escaping @Sendable () -> Bool = { true },
        session: URLSession = MoodleWebserviceClient.session,
        siteURL: URL = AppConstants.moodleBaseURL
    ) async throws -> CGImage {
        guard let request = downloadRequest(for: source, accessKey: accessKey, token: token, siteURL: siteURL) else {
            throw MoodleWebserviceError.malformedResponse(detail: "image URL")
        }
        let delegate = InlineImageRedirects(siteURL: siteURL, posts: request.httpMethod == "POST", isCurrent: isCurrent)
        let (location, response) = try await download(
            request, expectedSize: 0, limit: inlineImageByteLimit, delegate: delegate, session: session,
            isCurrent: isCurrent, progress: { _ in }
        )
        defer { try? FileManager.default.removeItem(at: location) }
        let size = (try? FileManager.default.attributesOfItem(atPath: location.path))?[.size] as? Int ?? 0
        guard size <= inlineImageByteLimit else { throw MoodleWebserviceError.malformedResponse(detail: "too large") }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              baseType(http.value(forHTTPHeaderField: "Content-Type"))?.hasPrefix("image/") == true else {
            throw MoodleWebserviceError.malformedResponse(detail: "not an image")
        }
        return try decodedImage(at: location, maxPixelSize: maxPixelSize)
    }

    static func decodedImage(at location: URL, maxPixelSize: Int) throws -> CGImage {
        guard let image = CGImageSourceCreateWithURL(location as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              max(width, height) <= inlineImagePixelLimit else {
            throw MoodleWebserviceError.malformedResponse(detail: "image size")
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, min(maxPixelSize, inlineImagePixelLimit)),
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(image, 0, options as CFDictionary) else {
            throw MoodleWebserviceError.malformedResponse(detail: "image data")
        }
        return thumbnail
    }

    /// HTTPS on the site's host and port, the host written without a trailing dot.
    static func isSiteOrigin(_ url: URL, siteURL: URL) -> Bool {
        url.scheme?.lowercased() == "https" && siteURL.scheme?.lowercased() == "https"
            && url.host?.hasSuffix(".") == false
            && url.host.map(TLSPinMatcher.hostName) == siteURL.host.map(TLSPinMatcher.hostName)
            && (url.port ?? 443) == (siteURL.port ?? 443)
    }

    /// A segment the server could resolve out of the file path or split, at any depth of
    /// percent-decoding: `.`, `..`, a `..;` form, or one holding `/` or `\`.
    static func hasUnsafeSegment(_ url: URL) -> Bool {
        guard let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath else { return true }
        return path.split(separator: "/", omittingEmptySubsequences: false).contains { segment in
            MoodleCredentialScrub.decodedForms(String(segment)).contains { name in
                name == "." || name == ".." || name.hasPrefix(".;") || name.hasPrefix("..;")
                    || name.contains("/") || name.contains("\\")
            }
        }
    }

    /// User information, a `token` or `wstoken` parameter or a `/wstoken/` segment, in any case.
    static func carriesCredential(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return true }
        if components.percentEncodedUser != nil || components.percentEncodedPassword != nil { return true }
        if (components.percentEncodedQueryItems ?? []).contains(where: { MoodleCredentialScrub.isCredentialName($0.name) }) {
            return true
        }
        return components.percentEncodedPath.split(separator: "/").contains { segment in
            MoodleCredentialScrub.decodedForms(String(segment)).contains { $0.lowercased() == "wstoken" }
        }
    }

    private static let fileScripts = ["/webservice/pluginfile.php/", "/pluginfile.php/"]

    /// A stored file of the site that `downloadRequest` can fetch.
    static func isFileSource(_ url: URL, siteURL: URL) -> Bool {
        guard isSiteOrigin(url, siteURL: siteURL), !hasUnsafeSegment(url), url.user == nil, url.password == nil,
              let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath else { return false }
        return fileScripts.contains { path.hasPrefix($0) }
    }

    /// A redirect target a file request may follow; the form mode, whose request carries the token,
    /// does not go on to the private-key path.
    static func isFileHop(_ url: URL, siteURL: URL, posts: Bool = false) -> Bool {
        guard isSiteOrigin(url, siteURL: siteURL), !hasUnsafeSegment(url), !carriesCredential(url),
              let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath else { return false }
        let scripts = posts ? fileScripts : fileScripts + ["/tokenpluginfile.php/"]
        return scripts.contains { path.hasPrefix($0) }
    }

    static func fetch(
        _ request: URLRequest,
        mimeType: String?,
        expectedSize: Int,
        session: URLSession = MoodleWebserviceClient.session,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        let (location, response) = try await download(
            request, expectedSize: expectedSize, limit: nil, delegate: redirectGuard(for: request), session: session,
            progress: progress
        )
        do {
            try check(response, at: location, mimeType: mimeType)
            return location
        } catch {
            try? FileManager.default.removeItem(at: location)
            throw error
        }
    }

    /// Moodle sends a stored file with the MIME type it lists for it, so another type is a page
    /// standing in for the file. A file it lists as `document/unknown` comes as
    /// `application/octet-stream`, and one it lists with no type as any type, so any type but a page
    /// passes for either. A web service error comes as JSON and throws its own case, even for a JSON
    /// file, whose own type the error shares.
    static func check(_ response: URLResponse, at location: URL, mimeType: String?) throws {
        guard let http = response as? HTTPURLResponse else {
            throw MoodleWebserviceError.malformedResponse(detail: "No HTTP response")
        }
        let served = baseType(http.value(forHTTPHeaderField: "Content-Type"))
        let expected = baseType(mimeType)
        if served == "application/json", let error = moodleError(at: location) { throw error }
        guard http.statusCode == 200 else { throw MoodleWebserviceError.httpStatus(code: http.statusCode) }
        let listed = expected.flatMap { $0.isEmpty || $0 == "document/unknown" ? nil : $0 }
        let isFile = listed.map { served == $0 } ?? (served != "text/html")
        if !isFile { throw MoodleWebserviceError.malformedResponse(detail: served ?? "") }
    }

    private static let errorReplyLimit = 64 * 1024

    private static func moodleError(at location: URL) -> MoodleWebserviceError? {
        guard let size = (try? FileManager.default.attributesOfItem(atPath: location.path))?[.size] as? Int,
              size <= errorReplyLimit, let data = try? Data(contentsOf: location) else { return nil }
        return MoodleWebserviceError.from(jsonData: data)
    }

    private static func baseType(_ raw: String?) -> String? {
        raw?.split(separator: ";", maxSplits: 1).first.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
    }

    private static func download(
        _ request: URLRequest,
        expectedSize: Int,
        limit: Int?,
        delegate: (any URLSessionTaskDelegate)?,
        session: URLSession,
        isCurrent: @Sendable () -> Bool = { true },
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> (URL, URLResponse) {
        let running = RunningTransfer()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let task = session.downloadTask(with: request) { location, response, error in
                    running.finish()
                    if running.wasTooLarge {
                        continuation.resume(throwing: MoodleWebserviceError.malformedResponse(detail: "too large"))
                        return
                    }
                    if let error {
                        continuation.resume(throwing: Self.mapped(error))
                        return
                    }
                    guard let location, let response else {
                        continuation.resume(throwing: MoodleWebserviceError.malformedResponse(detail: "No file"))
                        return
                    }
                    // The system deletes `location` once this handler returns.
                    let kept = FileManager.default.temporaryDirectory
                        .appendingPathComponent("MoodleDownload-\(UUID().uuidString)")
                    do {
                        try FileManager.default.moveItem(at: location, to: kept)
                        continuation.resume(returning: (kept, response))
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
                task.delegate = delegate
                let observation = task.progress.observe(\.completedUnitCount) { transfer, _ in
                    if let limit, max(transfer.completedUnitCount, transfer.totalUnitCount) > Int64(limit) {
                        running.stopTooLarge()
                        return
                    }
                    let total = transfer.totalUnitCount > 0 ? transfer.totalUnitCount : Int64(expectedSize)
                    progress(total > 0 ? min(1, Double(transfer.completedUnitCount) / Double(total)) : 0)
                }
                if !isCurrent() { running.cancel() }
                running.start(task, observation)
            }
        } onCancel: {
            running.cancel()
        }
    }

    private static func mapped(_ error: any Error) -> any Error {
        guard let urlError = error as? URLError else { return error }
        if urlError.code == .cancelled { return CancellationError() }
        return MoodleWebserviceError.network(urlError)
    }
}

private nonisolated final class RunningTransfer: @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionDownloadTask?
    private var observation: NSKeyValueObservation?
    private var isCancelled = false
    private var tooLarge = false

    var wasTooLarge: Bool { lock.withLock { tooLarge } }

    func stopTooLarge() {
        let task = lock.withLock {
            tooLarge = true
            return self.task
        }
        task?.cancel()
    }

    func start(_ task: URLSessionDownloadTask, _ observation: NSKeyValueObservation) {
        let cancelled = lock.withLock {
            self.task = task
            self.observation = observation
            return isCancelled
        }
        if cancelled { task.cancel() } else { task.resume() }
    }

    func cancel() {
        let task = lock.withLock {
            isCancelled = true
            return self.task
        }
        task?.cancel()
    }

    func finish() {
        let observation = lock.withLock {
            defer { self.observation = nil }
            return self.observation
        }
        observation?.invalidate()
    }
}

/// Stops a redirect off the site's file paths or after the sign-in ended; a POST with the token
/// also follows `CredentialPost`'s rules. TLS challenges go to the pinning delegate, as the
/// session's would.
nonisolated final class InlineImageRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    let siteURL: URL
    let posts: Bool
    let isCurrent: @Sendable () -> Bool

    init(siteURL: URL, posts: Bool, isCurrent: @escaping @Sendable () -> Bool = { true }) {
        self.siteURL = siteURL
        self.posts = posts
        self.isCurrent = isCurrent
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard isCurrent(), let url = request.url, MoodleFileTransfer.isFileHop(url, siteURL: siteURL, posts: posts) else {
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
