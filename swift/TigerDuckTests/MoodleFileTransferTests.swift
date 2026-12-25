import Foundation
import ImageIO
import os
import Testing
@testable import TigerDuck

@Suite(.serialized)
struct MoodleFileTransferTests {
    private static let site = URL(string: "https://moodle2.ntust.edu.tw")!
    private static let key = "0123456789abcdef0123456789abcdef"

    @Test("a file takes the private access key under tokenpluginfile, keeping its path and parameters")
    func accessKeyPath() throws {
        let file = try #require(URL(string: "https://moodle2.ntust.edu.tw/webservice/pluginfile.php/31/mod_resource/content/2/%E8%AA%B2%E7%A8%8B.pdf?forcedownload=1"))
        let siteFile = try #require(URL(string: "https://moodle2.ntust.edu.tw/pluginfile.php/123/mod_forum/attachment/7001/scope.pdf?token=old"))

        let request = try #require(MoodleFileTransfer.downloadRequest(for: file, accessKey: Self.key, token: "t0k3n", siteURL: Self.site))
        #expect(request.url?.absoluteString
            == "https://moodle2.ntust.edu.tw/tokenpluginfile.php/\(Self.key)/31/mod_resource/content/2/%E8%AA%B2%E7%A8%8B.pdf?forcedownload=1")
        #expect(request.httpMethod == "GET")
        #expect(request.httpBody == nil)
        #expect(MoodleFileTransfer.downloadRequest(for: siteFile, accessKey: Self.key, token: "t0k3n", siteURL: Self.site)?.url?.absoluteString
            == "https://moodle2.ntust.edu.tw/tokenpluginfile.php/\(Self.key)/123/mod_forum/attachment/7001/scope.pdf")
    }

    @Test("without a key the file is a POST to the web service path with the token in the form, not the URL",
          arguments: [nil, ""])
    func tokenFallback(accessKey: String?) throws {
        let siteFile = try #require(URL(string: "https://moodle2.ntust.edu.tw/pluginfile.php/123/mod_forum/attachment/7001/scope.pdf?token=old"))

        let request = try #require(MoodleFileTransfer.downloadRequest(for: siteFile, accessKey: accessKey, token: "t0k3n", siteURL: Self.site))
        #expect(request.url?.absoluteString == "https://moodle2.ntust.edu.tw/webservice/pluginfile.php/123/mod_forum/attachment/7001/scope.pdf")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
        #expect(request.httpBody == Data("token=t0k3n".utf8))
    }

    @Test("no key goes to another host, over plain HTTP or to a page that is not a file", arguments: [
        "https://evil.example/webservice/pluginfile.php/31/mod_resource/content/2/a.pdf",
        "http://moodle2.ntust.edu.tw/webservice/pluginfile.php/31/mod_resource/content/2/a.pdf",
        "https://moodle2.ntust.edu.tw/mod/resource/view.php?id=9101",
        "https://moodle2.ntust.edu.tw/pluginfile.php?file=/31/mod_resource/content/2/a.pdf",
    ])
    func refusesOtherURLs(_ url: String) throws {
        let file = try #require(URL(string: url))
        #expect(MoodleFileTransfer.downloadRequest(for: file, accessKey: Self.key, token: "t0k3n", siteURL: Self.site) == nil)
    }

    private static func response(_ status: Int = 200, type: String?) -> HTTPURLResponse {
        HTTPURLResponse(
            url: site, statusCode: status, httpVersion: "HTTP/1.1",
            headerFields: type.map { ["Content-Type": $0] } ?? [:]
        )!
    }

    private static func body(_ text: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data(text.utf8).write(to: url)
        return url
    }

    @Test("a reply of the file's own type passes, its parameters and case aside")
    func matchingType() throws {
        let file = try Self.body("%PDF")
        defer { try? FileManager.default.removeItem(at: file) }

        try MoodleFileTransfer.check(Self.response(type: "Application/PDF; name=a.pdf"), at: file, mimeType: "application/pdf")
        try MoodleFileTransfer.check(Self.response(type: "text/plain; charset=utf-8"), at: file, mimeType: "text/plain")
    }

    @Test("a page standing in for the file fails, and so does an error status")
    func otherTypeFails() throws {
        let file = try Self.body("<html>Sign in</html>")
        defer { try? FileManager.default.removeItem(at: file) }

        #expect(throws: MoodleWebserviceError.malformedResponse(detail: "text/html")) {
            try MoodleFileTransfer.check(Self.response(type: "text/html; charset=utf-8"), at: file, mimeType: "application/pdf")
        }
        #expect(throws: MoodleWebserviceError.httpStatus(code: 404)) {
            try MoodleFileTransfer.check(Self.response(404, type: "application/pdf"), at: file, mimeType: "application/pdf")
        }
    }

    /// Moodle sends a file it lists as `document/unknown` as `application/octet-stream`
    /// (https://github.com/tigerduck-app/tigerduck-app/issues/576).
    @Test("a file of a type Moodle does not know passes as any type but a page or a web service error")
    func unknownType() throws {
        let file = try Self.body("Rar!")
        let page = try Self.body("<html>Sign in</html>")
        let error = try Self.body(#"{"error": "Invalid token", "errorcode": "invalidtoken"}"#)
        defer {
            for url in [file, page, error] { try? FileManager.default.removeItem(at: url) }
        }

        #expect(throws: Never.self) {
            try MoodleFileTransfer.check(Self.response(type: "application/octet-stream"), at: file, mimeType: "document/unknown")
        }
        #expect(throws: Never.self) {
            try MoodleFileTransfer.check(Self.response(type: "application/x-rar-compressed"), at: file, mimeType: "Document/Unknown")
        }
        #expect(throws: MoodleWebserviceError.malformedResponse(detail: "text/html")) {
            try MoodleFileTransfer.check(Self.response(type: "text/html; charset=utf-8"), at: page, mimeType: "document/unknown")
        }
        #expect(throws: MoodleWebserviceError.invalidToken) {
            try MoodleFileTransfer.check(Self.response(type: "application/json"), at: error, mimeType: "document/unknown")
        }
    }

    @Test("a file listed without a type passes as any type but a page", arguments: [nil, ""] as [String?])
    func unlistedType(_ mimeType: String?) throws {
        let file = try Self.body("%PDF-1.7")
        let page = try Self.body("<html>Sign in</html>")
        defer {
            for url in [file, page] { try? FileManager.default.removeItem(at: url) }
        }

        #expect(throws: Never.self) {
            try MoodleFileTransfer.check(Self.response(type: "application/pdf"), at: file, mimeType: mimeType)
        }
        #expect(throws: MoodleWebserviceError.malformedResponse(detail: "text/html")) {
            try MoodleFileTransfer.check(Self.response(type: "text/html; charset=utf-8"), at: page, mimeType: mimeType)
        }
    }

    @Test("a web service error in place of the file throws its own case, so a stale token renews")
    func webServiceError() throws {
        let file = try Self.body(#"{"error": "Invalid token", "errorcode": "invalidtoken"}"#)
        defer { try? FileManager.default.removeItem(at: file) }

        #expect(throws: MoodleWebserviceError.invalidToken) {
            try MoodleFileTransfer.check(Self.response(type: "application/json"), at: file, mimeType: "application/pdf")
        }
    }

    @Test("a JSON file is kept, but a web service error in its place throws its case all the same")
    func jsonFile() throws {
        let error = try Self.body(#"{"error": "Invalid token", "errorcode": "invalidtoken"}"#)
        let file = try Self.body(#"[{"week": 1, "topic": "HTTP"}]"#)
        defer {
            try? FileManager.default.removeItem(at: error)
            try? FileManager.default.removeItem(at: file)
        }

        #expect(throws: MoodleWebserviceError.invalidToken) {
            try MoodleFileTransfer.check(Self.response(type: "application/json"), at: error, mimeType: "application/json")
        }
        try MoodleFileTransfer.check(Self.response(type: "application/json"), at: file, mimeType: "application/json")
    }

    @Test("a download lands in a temporary file with the reply's bytes")
    func fetch() async throws {
        let url = try #require(URL(string: "https://moodle-stub.invalid/tokenpluginfile.php/\(Self.key)/\(UUID().uuidString)/a.pdf"))
        SettingsAPIStub.enqueue(
            .init(statusCode: 200, body: Data("%PDF-1.7".utf8), headerFields: ["Content-Type": "application/pdf"]),
            for: url
        )
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]

        let copy = try await MoodleFileTransfer.fetch(
            URLRequest(url: url), mimeType: "application/pdf", expectedSize: 8, for: testSignIn, session: URLSession(configuration: config)
        ) { _ in }
        defer { try? FileManager.default.removeItem(at: copy) }

        #expect(try Data(contentsOf: copy) == Data("%PDF-1.7".utf8))
        #expect(SettingsAPIStub.requests(for: url).count == 1)
    }

    @Test("a download tells its share while it arrives, from the reply's length or else the listed size", arguments: [true, false])
    func progress(tellsLength: Bool) async throws {
        let url = try #require(URL(string: "https://moodle-stub.invalid/tokenpluginfile.php/\(Self.key)/\(UUID().uuidString)/a.pdf"))
        let size = SettingsAPIStub.sniffedBytes * 2
        let rest = SettingsAPIStub.ReplyGate()
        var headers = ["Content-Type": "application/pdf"]
        if tellsLength { headers["Content-Length"] = String(size) }
        SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(count: size), headerFields: headers, bodyGate: rest), for: url)
        let shares = OSAllocatedUnfairLock(initialState: [Double]())

        async let copy = MoodleFileTransfer.fetch(
            URLRequest(url: url), mimeType: "application/pdf", expectedSize: size, for: testSignIn, session: Self.stubSession()
        ) { share in shares.withLock { $0.append(share) } }
        try? await waitUntil(timeout: .seconds(10)) { shares.withLock { $0.last == 0.5 } }
        let halfway = shares.withLock { $0.last }
        rest.open()
        try FileManager.default.removeItem(at: await copy)

        #expect(halfway == 0.5)
        #expect(shares.withLock { $0.last } == 1)
    }

    @Test("a download whose reply is not the file leaves no temporary file behind")
    func fetchFailureCleansUp() async throws {
        let url = try #require(URL(string: "https://moodle-stub.invalid/tokenpluginfile.php/\(Self.key)/\(UUID().uuidString)/a.pdf"))
        SettingsAPIStub.enqueue(
            .init(statusCode: 200, body: Data("<html></html>".utf8), headerFields: ["Content-Type": "text/html"]),
            for: url
        )
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        let before = Self.temporaryDownloads()

        await #expect(throws: MoodleWebserviceError.malformedResponse(detail: "text/html")) {
            try await MoodleFileTransfer.fetch(
                URLRequest(url: url), mimeType: "application/pdf", expectedSize: 13, for: testSignIn, session: URLSession(configuration: config)
            ) { _ in }
        }
        #expect(Self.temporaryDownloads() == before)
    }

    private static let stubSite = URL(string: "https://moodle-stub.invalid")!

    private static func stubSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        return URLSession(configuration: config)
    }

    private static func png(width: Int, height: Int) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    @Test("an inline image loads through the access key's GET and leaves no temporary file")
    func inlineImageWithKey() async throws {
        let path = "/pluginfile.php/37/mod_label/intro/\(UUID().uuidString).png"
        let source = try #require(URL(string: "https://moodle-stub.invalid\(path)"))
        let served = try #require(URL(string: "https://moodle-stub.invalid/tokenpluginfile.php/\(Self.key)\(path.dropFirst("/pluginfile.php".count))"))
        SettingsAPIStub.enqueue(
            .init(statusCode: 200, body: try Self.png(width: 400, height: 200), headerFields: ["Content-Type": "image/png"]),
            for: served
        )
        let before = Self.temporaryDownloads()

        let image = try await MoodleFileTransfer.inlineImage(
            from: source, maxPixelSize: 100, accessKey: Self.key, token: "t0k3n", session: Self.stubSession(), siteURL: Self.stubSite
        )

        #expect((image.width, image.height) == (100, 50))
        #expect(SettingsAPIStub.requests(for: served).count == 1)
        #expect(Self.temporaryDownloads() == before)
    }

    @Test("without a key an inline image is the web service POST, the token never in its URL")
    func inlineImageWithoutKey() async throws {
        let path = "/37/mod_label/intro/\(UUID().uuidString).png"
        let source = try #require(URL(string: "https://moodle-stub.invalid/pluginfile.php\(path)"))
        let served = try #require(URL(string: "https://moodle-stub.invalid/webservice/pluginfile.php\(path)"))
        SettingsAPIStub.enqueue(
            .init(statusCode: 200, body: try Self.png(width: 20, height: 20), headerFields: ["Content-Type": "image/png"]),
            for: served
        )

        _ = try await MoodleFileTransfer.inlineImage(
            from: source, maxPixelSize: 100, accessKey: nil, token: "t0k3n", session: Self.stubSession(), siteURL: Self.stubSite
        )

        let request = try #require(SettingsAPIStub.requests(for: served).first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.query == nil)
        #expect(SettingsAPIStub.bodyData(from: request) == Data("token=t0k3n".utf8))
    }

    @Test("a source the transfer would not fetch sends nothing", arguments: [
        "https://other.invalid/pluginfile.php/37/a.png",
        "https://moodle-stub.invalid/mod/page/view.php?id=1",
        "https://moodle-stub.invalid:8443/pluginfile.php/37/a.png",
        "https://moodle-stub.invalid/pluginfile.php/../x",
        "https://moodle-stub.invalid/pluginfile.php/37/%2e%2e/x.png",
        "https://moodle-stub.invalid/pluginfile.php/37/%2E%2e/x.png",
        "https://moodle-stub.invalid/pluginfile.php/37/./x.png",
    ])
    func inlineImageRefused(_ raw: String) async throws {
        let source = try #require(URL(string: raw))

        await #expect(throws: MoodleWebserviceError.self) {
            try await MoodleFileTransfer.inlineImage(
                from: source, maxPixelSize: 100, accessKey: Self.key, token: "t0k3n", session: Self.stubSession(), siteURL: Self.stubSite
            )
        }
        #expect(MoodleFileTransfer.downloadRequest(for: source, accessKey: Self.key, token: "t0k3n", siteURL: Self.stubSite) == nil)
    }

    private static func redirect(
        to target: String, posts: Bool, status: Int = 302, isCurrent: @escaping @Sendable () -> Bool = { true }
    ) async throws -> URLRequest? {
        let from = try #require(URL(string: "https://moodle2.ntust.edu.tw/webservice/pluginfile.php/37/a.png"))
        let request = try #require(MoodleFileTransfer.downloadRequest(
            for: from, accessKey: posts ? nil : key, token: "t0k3n", siteURL: site
        ))
        let delegate = MoodleFileRedirects(request: request, siteURL: site, staysOnFiles: true, isCurrent: isCurrent)
        let response = try #require(HTTPURLResponse(url: from, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Location": target]))
        var next = URLRequest(url: try #require(URL(string: target)))
        if posts {
            next.httpMethod = "POST"
            next.httpBody = Data("token=t0k3n".utf8)
        }
        let task = URLSession.shared.dataTask(with: from)
        return await withCheckedContinuation { continuation in
            delegate.urlSession(URLSession.shared, task: task, willPerformHTTPRedirection: response, newRequest: next) {
                continuation.resume(returning: $0)
            }
        }
    }

    @Test("a redirect stays only on the site's origin under a file path, in either mode", arguments: [false, true])
    func inlineImageRedirects(posts: Bool) async throws {
        let followed = try await Self.redirect(to: "https://moodle2.ntust.edu.tw/pluginfile.php/37/b.png", posts: posts)
        #expect(followed?.httpMethod == "GET")
        #expect(followed?.httpBody == nil)
        let resent = try await Self.redirect(to: "https://moodle2.ntust.edu.tw/pluginfile.php/37/b.png", posts: posts, status: 307)
        #expect((resent == nil) == posts)
        #expect(try await Self.redirect(to: "https://moodle2.ntust.edu.tw/login/index.php", posts: posts) == nil)
        #expect(try await Self.redirect(to: "https://evil.example/pluginfile.php/37/b.png", posts: posts) == nil)
        #expect(try await Self.redirect(to: "http://moodle2.ntust.edu.tw/pluginfile.php/37/b.png", posts: posts) == nil)
        #expect(try await Self.redirect(to: "https://moodle2.ntust.edu.tw/pluginfile.php/37/%2e%2e/%2e%2e/login/", posts: posts) == nil)
    }

    @Test("an image past 10 MB stops while it arrives, and one past 4,096 px is refused", .timeLimit(.minutes(1)))
    func inlineImageLimits() async throws {
        let large = try #require(URL(string: "https://moodle-stub.invalid/webservice/pluginfile.php/37/\(UUID().uuidString).png"))
        let size = MoodleFileTransfer.inlineImageByteLimit + 1
        let rest = SettingsAPIStub.ReplyGate()
        defer { rest.open() }
        SettingsAPIStub.enqueue(
            .init(
                statusCode: 200, body: Data(count: size),
                headerFields: ["Content-Type": "image/png", "Content-Length": String(size)], bodyGate: rest
            ),
            for: large
        )
        await #expect(throws: MoodleWebserviceError.malformedResponse(detail: "too large")) {
            try await MoodleFileTransfer.inlineImage(
                from: large, maxPixelSize: 100, accessKey: nil, token: "t0k3n", session: Self.stubSession(), siteURL: Self.stubSite
            )
        }

        let wide = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        try Self.png(width: MoodleFileTransfer.inlineImagePixelLimit + 1, height: 1).write(to: wide)
        defer { try? FileManager.default.removeItem(at: wide) }
        #expect(throws: MoodleWebserviceError.malformedResponse(detail: "image size")) {
            try MoodleFileTransfer.decodedImage(at: wide, maxPixelSize: 100)
        }
    }

    @Test("a file name that only begins as a dot segment loads; a whole dot segment does not, at any depth of encoding")
    func dotSegments() throws {
        for (name, unsafe) in [
            ("..;rubric.pdf", false), (".;a", false), ("...", false), ("%2e%2e%3Brubric.pdf", false),
            (".", true), ("..", true), (".;", true), ("..;", true), ("%2e%2e%3b", true), ("%252e%252e%253b", true),
        ] {
            let url = try #require(URL(string: "https://moodle2.ntust.edu.tw/pluginfile.php/37/\(name)/b.png"))
            #expect(MoodleFileTransfer.hasUnsafeSegment(url) == unsafe, "\(name)")
        }
    }

    @Test("a redirect carrying a credential, a split or dot segment, or a trailing-dot host is not followed", arguments: [false, true])
    func inlineImageRedirectRefusals(posts: Bool) async throws {
        for target in [
            "https://moodle2.ntust.edu.tw/pluginfile.php/37/b.png?WSToken=abc",
            "https://moodle2.ntust.edu.tw/pluginfile.php/37/b.png?%74oken=abc",
            "https://moodle2.ntust.edu.tw/webservice/pluginfile.php/wstoken/abc/37/b.png",
            "https://user:pw@moodle2.ntust.edu.tw/pluginfile.php/37/b.png",
            "https://moodle2.ntust.edu.tw/pluginfile.php/37/%2e%2e%2f/b.png",
            "https://moodle2.ntust.edu.tw/pluginfile.php/37/%252e%252e/b.png",
            "https://moodle2.ntust.edu.tw/pluginfile.php/37/..;/b.png",
            "https://moodle2.ntust.edu.tw/pluginfile.php/37/a%5Cb.png",
            "https://moodle2.ntust.edu.tw./pluginfile.php/37/b.png",
        ] {
            #expect(try await Self.redirect(to: target, posts: posts) == nil, "\(target)")
        }
        let own = try await Self.redirect(to: "https://moodle2.ntust.edu.tw/tokenpluginfile.php/\(Self.key)/37/b.png", posts: posts)
        #expect((own == nil) == posts)
        #expect(try await Self.redirect(to: "https://moodle2.ntust.edu.tw/tokenpluginfile.php/KEY/37/b.png", posts: posts) == nil)
    }

    @Test("an image load sends nothing once its sign-in has ended and follows no redirect after", .timeLimit(.minutes(1)))
    func inlineImageSignInEnded() async throws {
        let path = "/pluginfile.php/37/mod_label/intro/\(UUID().uuidString).png"
        let source = try #require(URL(string: "https://moodle-stub.invalid\(path)"))
        let served = try #require(URL(string: "https://moodle-stub.invalid/tokenpluginfile.php/\(Self.key)\(path.dropFirst("/pluginfile.php".count))"))

        await #expect(throws: CancellationError.self) {
            try await MoodleFileTransfer.inlineImage(
                from: source, maxPixelSize: 100, accessKey: Self.key, token: "t0k3n", isCurrent: { false },
                session: Self.stubSession(), siteURL: Self.stubSite
            )
        }
        #expect(SettingsAPIStub.requests(for: served).isEmpty)
        #expect(try await Self.redirect(to: "https://moodle2.ntust.edu.tw/pluginfile.php/37/b.png", posts: false, isCurrent: { false }) == nil)
    }

    @Test("an image source that carries a credential is refused before anything is sent")
    func inlineImageSourceWithCredential() async throws {
        let path = "/pluginfile.php/37/mod_label/intro/\(UUID().uuidString).png"
        let source = try #require(URL(string: "https://moodle-stub.invalid\(path)?token=abc"))
        let served = try #require(URL(string: "https://moodle-stub.invalid/tokenpluginfile.php/\(Self.key)\(path.dropFirst("/pluginfile.php".count))"))

        await #expect(throws: MoodleWebserviceError.self) {
            try await MoodleFileTransfer.inlineImage(
                from: source, maxPixelSize: 100, accessKey: Self.key, token: "t0k3n",
                session: Self.stubSession(), siteURL: Self.stubSite
            )
        }
        #expect(SettingsAPIStub.requests(for: served).isEmpty)
    }

    private static func temporaryDownloads() -> Set<String> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)) ?? []
        return Set(names.filter { $0.hasPrefix("MoodleDownload-") })
    }
}
