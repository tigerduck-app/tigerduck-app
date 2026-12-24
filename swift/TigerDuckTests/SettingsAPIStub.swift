// `URLProtocol` double and the only test seam into `SettingsDocumentClient`, a concrete actor
// whose `init` takes a `URLSession`. Must stay `nonisolated`: `URLSession` calls `startLoading()`
// synchronously on a background queue. `lock` guards the `nonisolated(unsafe)` queues and logs.
import Foundation
@testable import TigerDuck

nonisolated final class SettingsAPIStub: URLProtocol {
    nonisolated struct StubResponse {
        let statusCode: Int
        let body: Data
        var headerFields: [String: String] = [:]
        var failure: URLError.Code?
        var gate: ReplyGate?
        /// Where the answer says it came from, as after a redirect; the request's URL when nil.
        var url: URL?
        /// Holds the body past its first `sniffedBytes`, after the status and headers, until it opens.
        var bodyGate: ReplyGate?
        /// Where a redirect answer sends the client, unless the task's delegate refuses it.
        var followTo: URL?

        static func redirect(_ status: Int = 302, to url: URL, gate: ReplyGate? = nil) -> StubResponse {
            StubResponse(
                statusCode: status, body: Data(), headerFields: ["Location": url.absoluteString], gate: gate, followTo: url
            )
        }

        static var noReply: StubResponse {
            StubResponse(statusCode: 0, body: Data(), failure: .networkConnectionLost)
        }
    }

    /// A gate a failed test never opens gives its thread back after the longest request timeout a
    /// stub session sets, with no reply, as the request has ended by then.
    nonisolated final class ReplyGate: Sendable {
        private let opened = DispatchSemaphore(value: 0)
        func open() { opened.signal() }
        fileprivate func wait() -> Bool { opened.wait(timeout: .now() + .seconds(600)) == .success }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var responses: [String: [StubResponse]] = [:]
    nonisolated(unsafe) private static var requestLog: [String: [URLRequest]] = [:]
    nonisolated(unsafe) private static var arrivals: [URLRequest] = []

    static func uniqueBaseURL() -> URL {
        URL(string: "https://settings-stub.invalid/\(UUID().uuidString)/v4")!
    }

    static func makeClient(
        baseURL: URL,
        authHeaderProvider: @escaping @Sendable () async -> String? = { nil },
        versionGate: APIVersionGate? = nil
    ) -> SettingsDocumentClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        return SettingsDocumentClient(
            baseURLProvider: { baseURL },
            session: URLSession(configuration: config),
            auth: .signedIn(authHeaderProvider),
            versionGate: versionGate,
            for: testSignIn
        )
    }

    static func enqueue(_ response: StubResponse, for url: URL) {
        lock.lock(); defer { lock.unlock() }
        responses[url.absoluteString, default: []].append(response)
    }

    static func requests(for url: URL) -> [URLRequest] {
        lock.lock(); defer { lock.unlock() }
        return requestLog[url.absoluteString] ?? []
    }

    static func requests(under baseURL: URL) -> [URLRequest] {
        lock.lock(); defer { lock.unlock() }
        return arrivals.filter { $0.url?.absoluteString.hasPrefix(baseURL.absoluteString) == true }
    }

    /// `URLSession` may hand a `PUT`/`POST` body to a custom `URLProtocol`
    /// as either `httpBody` or `httpBodyStream` depending on how the
    /// request was constructed — read whichever is present. Reading only
    /// `httpBody` is the trap that makes naive `URLProtocol` body
    /// assertions silently vacuous.
    static func bodyData(from request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 4096
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: bufferSize)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }

    /// A Moodle web service call is filed under its URL with the form's `wstoken` added as a query
    /// item, so parallel tests that call one function under their own tokens get their own answers.
    /// The request's URL itself carries no token.
    /// An App Store lookup is filed without the query item that differs each time.
    private static func key(for url: URL, body: Data?) -> String {
        if url.host == AppStoreUpdateService.lookupURL.host, var lookup = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            lookup.queryItems?.removeAll { $0.name == "request" }
            return lookup.url?.absoluteString ?? url.absoluteString
        }
        guard url.path.hasSuffix("/webservice/rest/server.php"),
              let form = body.flatMap({ String(data: $0, encoding: .utf8) }),
              let token = form.split(separator: "&").first(where: { $0.hasPrefix("wstoken=") }) else {
            return url.absoluteString
        }
        return url.absoluteString + (url.query == nil ? "?" : "&") + token
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        // The stream reads once, so the log keeps the body as data.
        var logged = request
        let body = Self.bodyData(from: request)
        if let body { logged.httpBody = body }
        let key = Self.key(for: url, body: body)

        Self.lock.lock()
        Self.requestLog[key, default: []].append(logged)
        Self.arrivals.append(logged)
        let next = Self.responses[key]?.first
        if next != nil {
            Self.responses[key]?.removeFirst()
        }
        Self.lock.unlock()

        guard let next else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }
        guard let gate = next.gate else {
            reply(next, for: url)
            return
        }
        hold(until: gate) { $0.reply(next, for: url) }
    }

    // A protocol's client takes its calls on the thread that called `startLoading()`, so a held
    // step goes back to that thread's run loop.
    private func hold(until gate: ReplyGate, then step: @escaping @Sendable (SettingsAPIStub) -> Void) {
        let held = HeldReply(stub: self, runLoop: CFRunLoopGetCurrent())
        DispatchQueue.global().async {
            guard gate.wait() else { return }
            CFRunLoopPerformBlock(held.runLoop, CFRunLoopMode.defaultMode.rawValue) {
                guard !held.stub.stopped else { return }
                step(held.stub)
            }
            CFRunLoopWakeUp(held.runLoop)
        }
    }

    private struct HeldReply: @unchecked Sendable {
        let stub: SettingsAPIStub
        let runLoop: CFRunLoop
    }

    private func reply(_ next: StubResponse, for url: URL) {
        if let failure = next.failure {
            client?.urlProtocol(self, didFailWithError: URLError(failure))
            return
        }
        let response = HTTPURLResponse(
            url: next.url ?? url, statusCode: next.statusCode, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"].merging(next.headerFields) { $1 }
        )!
        if let target = next.followTo {
            let proposed = SSOServerStub.proposal(after: next.statusCode, of: request, body: Self.bodyData(from: request), to: target)
            switch SSOServerStub.decision(on: response, proposing: proposed, in: task) {
            case .follow(let hop):
                client?.urlProtocol(self, wasRedirectedTo: hop, redirectResponse: response)
                return
            case .undecided:
                client?.urlProtocol(self, didFailWithError: SSOServerStub.undecidedRedirect)
                return
            case .refuse:
                break
            }
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        guard let bodyGate = next.bodyGate else { return sendBody(next.body) }
        client?.urlProtocol(self, didLoad: next.body.prefix(Self.sniffedBytes))
        hold(until: bodyGate) { $0.sendBody(next.body.dropFirst(Self.sniffedBytes)) }
    }

    /// URLSession holds an image's status and headers back until the first bytes of its body arrive.
    static let sniffedBytes = 512

    private func sendBody(_ body: Data) {
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    // Only the loading thread, through its run loop, reads and writes it.
    private var stopped = false

    override func stopLoading() { stopped = true }
}
