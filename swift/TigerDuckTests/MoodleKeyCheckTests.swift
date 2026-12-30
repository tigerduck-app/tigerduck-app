import Foundation
import ImageIO
import os
import Testing
@testable import TigerDuck

struct MoodleKeyCheckTests {
    private static let site = URL(string: "https://moodle-stub.invalid")!
    private static let courseId = 20119

    private static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        return URLSession(configuration: config)
    }

    private static func endpoint(_ function: String, _ token: String) -> URL {
        URL(string: "https://moodle-stub.invalid/webservice/rest/server.php"
            + "?moodlewsrestformat=json&wsfunction=\(function)&wstoken=\(token)")!
    }

    private static func contentsEndpoint(_ token: String) -> URL {
        endpoint(MoodleCourseContentsService.contentsFunction, token)
    }

    private static func answer(_ body: String, for url: URL, gate: SettingsAPIStub.ReplyGate? = nil) {
        SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(body.utf8), gate: gate), for: url)
    }

    private static func contents(section: String = "Week 1", file: String = "slides.pdf", label: String = "<p>Read this</p>") -> String {
        """
        [{"id": 100, "name": "\(section)", "visible": 1, "summary": "", "section": 1, "uservisible": true, "modules": [
          {"id": 9101, "name": "Slides", "instance": 301, "visible": 1, "uservisible": true, "modname": "resource",
           "contents": [{"type": "file", "filename": "\(file)", "filepath": "/", "filesize": 8,
             "fileurl": "https://moodle2.ntust.edu.tw/webservice/pluginfile.php/31/mod_resource/content/1/slides.pdf",
             "timemodified": 1788100000, "mimetype": "application/pdf"}]},
          {"id": 9102, "name": "Note", "instance": 302, "visible": 1, "uservisible": true, "modname": "label",
           "description": "\(label)"}
        ]}]
        """
    }

    private actor Renewals {
        private(set) var count = 0
        func record() { count += 1 }
    }

    private static func tokens(_ token: String, renewals: Renewals = Renewals()) -> MoodleWebserviceClient.TokenSource {
        MoodleWebserviceClient.TokenSource(
            stored: { token },
            renew: { _ in
                await renewals.record()
                throw MoodleWebserviceError.missingStoredCredentials
            }
        )
    }

    private actor Keys {
        private var keys: [MoodleSiteInfoService.SiteInfo?]
        private(set) var lookups = 0

        init(_ keys: [String?]) {
            self.keys = keys.map { key in
                key.map { .init(userId: 42, functions: [MoodleCourseContentsService.contentsFunction], privateAccessKey: $0) }
            }
        }

        func next() throws -> MoodleSiteInfoService.SiteInfo {
            lookups += 1
            guard !keys.isEmpty, let info = keys.removeFirst() else {
                throw MoodleWebserviceError.transientNetwork(underlying: "timed out")
            }
            return info
        }

        nonisolated var service: MoodleSiteInfoService { MoodleSiteInfoService { _ in try await self.next() } }
    }

    private static func read(
        _ token: String, shown: MoodleCourseMaterials? = nil, for signIn: SignIn = testSignIn,
        siteInfo: MoodleSiteInfoService, renewals: Renewals = Renewals()
    ) async throws -> MoodleCourseMaterials {
        try await MoodleCourseAPI.materials(
            courseId: courseId, shown: shown, for: signIn, tokens: tokens(token, renewals: renewals),
            siteInfo: siteInfo, session: session(), siteURL: site
        )
    }

    private static func stored(_ materials: MoodleCourseMaterials) throws -> String {
        try #require(String(data: JSONEncoder().encode(materials), encoding: .utf8))
    }

    // MARK: - Materials

    @Test("a changed list is also checked with the key of a lookup sent once it had arrived")
    func changedListAsksAgain() async throws {
        let token = UUID().uuidString
        let keys = Keys(["0LDK3Y", "N3WK3Y"])
        let siteInfo = keys.service
        Self.answer(Self.contents(section: "Week N3WK3Y", file: "n3wk3y.pdf", label: "<p>Key N3WK3Y</p>"), for: Self.contentsEndpoint(token))

        let materials = try await Self.read(token, siteInfo: siteInfo)

        #expect(await keys.lookups == 2)
        #expect(materials.sections.first?.materials.map(\.id) == [9101])
        #expect(!(try Self.stored(materials)).lowercased().contains("n3wk3y"))
    }

    @Test("a list equal to the one on the page sends no further lookup")
    func unchangedListAsksNothing() async throws {
        let token = UUID().uuidString
        let keys = Keys(["K3Y", "K3Y"])
        let siteInfo = keys.service
        for _ in 0..<2 { Self.answer(Self.contents(), for: Self.contentsEndpoint(token)) }

        let first = try await Self.read(token, siteInfo: siteInfo)
        #expect(await keys.lookups == 2)
        let relaunched = try JSONDecoder().decode(MoodleCourseMaterials.self, from: JSONEncoder().encode(first))
        #expect(try await Self.read(token, shown: relaunched, siteInfo: siteInfo) == first)
        #expect(await keys.lookups == 2)
    }

    @Test("a lookup sent before an answer arrived is not taken for it; one sent after is shared", .timeLimit(.minutes(1)))
    func lookupsAreOrdered() async throws {
        let held = HeldLookups()
        let service = MoodleSiteInfoService { _ in
            await held.arrive()
            return .init(userId: 42, functions: [], privateAccessKey: "K3Y")
        }
        let token = UUID().uuidString
        let firstArrived = ContinuousClock.now
        let first = Task { try await service.siteInfo(token: token, for: testSignIn, sentAfter: firstArrived) }
        while await held.calls < 1 { await Task.yield() }
        let sharing = Task { try await service.siteInfo(token: token, for: testSignIn, sentAfter: firstArrived) }
        let secondArrived = ContinuousClock.now
        let second = Task { try await service.siteInfo(token: token, for: testSignIn, sentAfter: secondArrived) }
        while await held.calls < 2 { await Task.yield() }
        await held.open()

        #expect(try await [first.value, sharing.value, second.value].count == 3)
        #expect(await held.calls == 2)
    }

    @Test("a caller cancelled before it asks sends no lookup")
    @MainActor
    func cancelledCallerSendsNoLookup() async {
        let keys = Keys([nil])
        let signedIn = TestSignIn()
        let signIn = signedIn.signIn
        let service = keys.service
        let caller = Task { try await service.siteInfo(token: "token", for: signIn) }
        caller.cancel()
        await #expect(throws: CancellationError.self) { try await caller.value }
        #expect(await keys.lookups == 0)
    }

    @Test("the next sign-in gets no answer of the last one's lookup, with one token too")
    func lookupsBelongToASignIn() async throws {
        let keys = Keys(["0LDK3Y", "N3WK3Y"])
        let service = keys.service
        let token = UUID().uuidString
        let earlier = TestSignIn()

        for _ in 0..<2 { #expect(try await service.privateAccessKey(token: token, for: earlier.signIn) == "0LDK3Y") }
        #expect(await keys.lookups == 1)
        earlier.signOut()
        #expect(try await service.privateAccessKey(token: token, for: testSignIn) == "N3WK3Y")
    }

    @Test("a key the app cannot use is checked for, kept off the disk and never put in a URL")
    func unusableKey() async throws {
        let token = UUID().uuidString
        let info = Self.endpoint("core_webservice_get_site_info", token)
        for _ in 0..<2 { Self.answer(#"{"userid": 42, "userprivateaccesskey": "b@d-k3y"}"#, for: info) }
        Self.answer(Self.contents(section: "Week b@d-k3y", label: "<p>b@d-k3y</p>"), for: Self.contentsEndpoint(token))
        let session = Self.session()
        let siteInfo = MoodleSiteInfoService { try await MoodleSiteInfoService.fetchSiteInfo(token: $0, session: session, siteURL: Self.site) }

        let materials = try await Self.read(token, siteInfo: siteInfo)

        #expect(materials.staysInMemory)
        #expect(materials.sections.first?.materials.map(\.id) == [9101])
        #expect(!(try Self.stored(materials)).contains("b@d-k3y"))

        let file = "/webservice/pluginfile.php/31/\(UUID().uuidString).pdf"
        let served = try #require(URL(string: "https://moodle-stub.invalid\(file)"))
        SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data("%PDF".utf8), headerFields: ["Content-Type": "application/pdf"]), for: served)
        let copy = try await Self.download(served, Self.tokens(token), siteInfo: siteInfo)
        try? FileManager.default.removeItem(at: copy)
        #expect(SettingsAPIStub.requests(for: served).map(\.httpMethod) == ["POST"])
    }

    // MARK: - Through the store

    @MainActor
    private struct Page {
        let store: MoodleCourseStore
        let cache: MoodleFiles
        let root: URL

        init(_ token: String, siteInfo: MoodleSiteInfoService, signIn: SignIn = testSignIn, root: URL? = nil) {
            let root = root ?? FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            let cache = TestCache(
                cacheDir: root.appendingPathComponent("cache", isDirectory: true),
                persistentDir: root.appendingPathComponent("persistent", isDirectory: true)
            ).moodle
            let api = MoodleCourseAPI(
                functions: { try await siteInfo.functions(token: token, for: signIn) },
                forums: { _ in [] },
                discussions: { _, _ in [] },
                markViewed: { _, _ in },
                materials: { _, shown in try await MoodleKeyCheckTests.read(token, shown: shown, for: signIn, siteInfo: siteInfo) }
            )
            self.root = root
            self.cache = cache
            store = MoodleCourseStore(
                courseId: courseId, termCourseIds: [courseId],
                context: MoodleCacheContext(account: "B11399001", cache: cache, signIn: signIn), api: api,
                downloads: MoodleFileDownloads(root: root.appendingPathComponent("files", isDirectory: true))
            )
        }

        var onDisk: MoodleCourseMaterials? {
            cache.loadMoodleData(
                MoodleCourseMaterials.self, name: MoodleCourseMaterials.cacheName(courseId: courseId), account: "B11399001"
            )?.value
        }
    }

    @Test("a first lookup that fails is a failed read, not a course without materials", .timeLimit(.minutes(1)))
    @MainActor
    func failedFirstLookup() async throws {
        let token = UUID().uuidString
        let page = Page(token, siteInfo: Keys([nil]).service)
        defer { try? FileManager.default.removeItem(at: page.root) }

        await page.store.refreshMaterials()

        #expect(page.store.materials.status == .failed)
        #expect(page.store.materials.value == nil)
        #expect(page.onDisk == nil)
        #expect(SettingsAPIStub.requests(for: Self.contentsEndpoint(token)).isEmpty)
    }

    @Test("nothing of a changed list shows while its lookup runs or after it fails", .timeLimit(.minutes(1)))
    @MainActor
    func changedListWaitsForItsLookup() async throws {
        let token = UUID().uuidString
        let held = HeldLookups()
        let keys = Keys(["K3Y", "K3Y", nil])
        let holding = OSAllocatedUnfairLock(initialState: false)
        let siteInfo = MoodleSiteInfoService { _ in
            if holding.withLock({ $0 }) { await held.arrive() }
            return try await keys.next()
        }
        let page = Page(token, siteInfo: siteInfo)
        defer { try? FileManager.default.removeItem(at: page.root) }
        Self.answer(Self.contents(), for: Self.contentsEndpoint(token))
        await page.store.refreshMaterials()
        let shown = try #require(page.store.materials.value)
        #expect(page.onDisk == shown)

        holding.withLock { $0 = true }
        Self.answer(Self.contents(section: "Week 2"), for: Self.contentsEndpoint(token))
        let refresh = Task { await page.store.refreshMaterials() }
        while await held.calls == 0 { await Task.yield() }
        #expect(page.store.materials.value == shown)
        #expect(page.onDisk == shown)
        await held.open()
        await refresh.value

        #expect(page.store.materials.status == .failed)
        #expect(page.store.materials.value == shown)
        #expect(page.onDisk == shown)
    }

    // MARK: - Names

    @Test("a token or key in a file's name, path or address, or in a link, is neither kept nor used")
    func fileNamesAndLinks() async throws {
        let token = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let json = #"""
        [{"id": 100, "name": "Week 1", "visible": 1, "summary": "", "section": 1, "uservisible": true, "modules": [
          {"id": 1, "name": "Folder K3YVALUE", "instance": 301, "visible": 1, "uservisible": true, "modname": "folder", "contents": [
            {"type": "file", "filename": "aK3YVALUE.pdf", "filepath": "/K3YVALUE/", "filesize": 8, "timemodified": 1788100000,
             "fileurl": "https://moodle2.ntust.edu.tw/webservice/pluginfile.php/31/mod_folder/content/1/a.pdf?token=TOKEN&forcedownload=1"},
            {"type": "file", "filename": "aTOKEN.pdf", "filepath": "/K3YVALUE/", "filesize": 8, "timemodified": 1788100000,
             "fileurl": "https://moodle2.ntust.edu.tw/tokenpluginfile.php/K3YVALUE/31/mod_folder/content/1/b.pdf"},
            {"type": "file", "filename": "c.pdf", "filepath": "/", "filesize": 8, "timemodified": 1788100000,
             "fileurl": "https://moodle2.ntust.edu.tw/webservice/pluginfile.php/31/mod_folder/content/1/K3YVALUE.pdf"}]},
          {"id": 2, "name": "Own link", "instance": 302, "visible": 1, "uservisible": true, "modname": "url", "contents": [
            {"type": "url", "filename": "x", "fileurl": "https://moodle2.ntust.edu.tw/pluginfile.php/9/a.pdf?token=TOKEN"}]},
          {"id": 3, "name": "Leaking link", "instance": 303, "visible": 1, "uservisible": true, "modname": "url", "contents": [
            {"type": "url", "filename": "x", "fileurl": "https://example.com/?u=TOKEN"}]},
          {"id": 4, "name": "Ordinary link", "instance": 304, "visible": 1, "uservisible": true, "modname": "url", "contents": [
            {"type": "url", "filename": "x", "fileurl": "https://example.com/a?token=theirs#b"}]}
        ]}]
        """#.replacingOccurrences(of: "TOKEN", with: token)
        Self.answer(json, for: Self.contentsEndpoint(token))

        let materials = try await Self.read(token, siteInfo: Keys(["K3YVALUE", "K3YVALUE"]).service)

        let kept = try Self.stored(materials)
        #expect(!kept.contains(token) && !kept.contains("K3YVALUE"))
        let shown = try #require(materials.sections.first?.materials)
        #expect(shown.map(\.id) == [1, 2, 4])
        #expect(shown[1].content == .link(URL(string: "https://moodle2.ntust.edu.tw/pluginfile.php/9/a.pdf")!))
        #expect(shown[2].content == .link(URL(string: "https://example.com/a?token=theirs#b")!))
        guard case .folder(let files) = shown[0].content else {
            Issue.record("the folder's files are gone")
            return
        }
        #expect(files.map(\.url) == [
            "https://moodle2.ntust.edu.tw/webservice/pluginfile.php/31/mod_folder/content/1/a.pdf?forcedownload=1",
            "https://moodle2.ntust.edu.tw/pluginfile.php/31/mod_folder/content/1/b.pdf",
        ])
        #expect(files[0].name == files[1].name && files[0].path == files[1].path)
    }

    @Test("two files whose names become equal keep their own rows and copies, after a relaunch too")
    @MainActor
    func equalNamesStayApart() async throws {
        let token = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let json = #"""
        [{"id": 100, "name": "Week 1", "visible": 1, "summary": "", "section": 1, "uservisible": true, "modules": [
          {"id": 1, "name": "Folder", "instance": 301, "visible": 1, "uservisible": true, "modname": "folder", "contents": [
            {"type": "file", "filename": "aK3YVALUE.pdf", "filepath": "/", "filesize": 8, "timemodified": 1788100000,
             "fileurl": "https://moodle2.ntust.edu.tw/webservice/pluginfile.php/31/mod_folder/content/1/a.pdf"},
            {"type": "file", "filename": "aTOKEN.pdf", "filepath": "/", "filesize": 8, "timemodified": 1788100000,
             "fileurl": "https://moodle2.ntust.edu.tw/webservice/pluginfile.php/31/mod_folder/content/1/b.pdf"}]}
        ]}]
        """#.replacingOccurrences(of: "TOKEN", with: token)
        Self.answer(json, for: Self.contentsEndpoint(token))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let siteInfo = Keys(["K3YVALUE", "K3YVALUE"]).service
        let page = Page(token, siteInfo: siteInfo, root: root)
        await page.store.refreshMaterials()
        let refs = try #require(page.store.materials.value?.fileRefs)
        try #require(refs.count == 2)
        #expect(refs[0].file.name == refs[1].file.name)
        let rows = try #require(page.store.materials.value?.sections.first).materials.flatMap { material in
            MoodleMaterialRow.rows(of: MoodleMaterialSection(id: 100, name: "", materials: [material]))
        }
        #expect(Set(rows.map(\.id)).count == rows.count)
        let downloads = MoodleFileDownloads(root: root.appendingPathComponent("files", isDirectory: true))
        for (ref, text) in zip(refs, ["first", "second"]) {
            _ = await downloads.download(ref.file, to: page.store.location(of: ref.file, in: ref.owner), fetch: { _, _ in
                let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try Data(text.utf8).write(to: temporary)
                return temporary
            }, for: testSignIn)
        }

        let relaunched = Page(token, siteInfo: siteInfo, root: root).store
        let copies = try #require(relaunched.materials.value?.fileRefs).map { relaunched.location(of: $0.file, in: $0.owner) }
        #expect(try copies.map { try String(contentsOf: $0, encoding: .utf8) } == ["first", "second"])
        #expect(copies.allSatisfy { !$0.path.contains(token) && !$0.path.contains("K3YVALUE") })
    }

    // MARK: - Sign-out

    @Test("a lookup whose sign-in ends before it is sent sends nothing", .timeLimit(.minutes(1)))
    func lookupPausedAcrossSignOut() async throws {
        let token = UUID().uuidString
        let held = HeldLookups()
        let session = Self.session()
        let service = MoodleSiteInfoService { token in
            await held.arrive()
            return try await MoodleSiteInfoService.fetchSiteInfo(token: token, session: session, siteURL: Self.site)
        }
        let current = TestSignIn()
        let reads = (0..<2).map { _ in Task { try await Self.read(token, for: current.signIn, siteInfo: service) } }
        while await held.calls == 0 { await Task.yield() }

        current.signOut()
        await held.open()

        for read in reads { await #expect(throws: CancellationError.self) { try await read.value } }
        #expect(SettingsAPIStub.requests(for: Self.endpoint("core_webservice_get_site_info", token)).isEmpty)
        #expect(SettingsAPIStub.requests(for: Self.contentsEndpoint(token)).isEmpty)
    }

    @Test("a sign-in that ends once its token was read sends no request with it")
    func dispatchAfterSignOut() async throws {
        let token = UUID().uuidString
        let current = TestSignIn()

        await #expect(throws: CancellationError.self) {
            try await MoodleWebserviceClient.withRenewingToken(Self.tokens(token).bound(to: current.signIn)) { token in
                current.signOut()
                return try await MoodleCourseContentsService.contents(
                    courseId: Self.courseId, token: token, session: Self.session(), siteURL: Self.site
                )
            }
        }
        #expect(SettingsAPIStub.requests(for: Self.contentsEndpoint(token)).isEmpty)
    }

    @Test("a rejected token is not renewed once the sign-in has ended", .timeLimit(.minutes(1)))
    func rejectionAfterSignOut() async throws {
        let token = UUID().uuidString
        let gate = SettingsAPIStub.ReplyGate()
        Self.answer(#"{"exception": "moodle_exception", "errorcode": "invalidtoken"}"#, for: Self.contentsEndpoint(token), gate: gate)
        let current = TestSignIn()
        let renewals = Renewals()
        let siteInfo = Keys(["K3Y"]).service
        let read = Task { try await Self.read(token, for: current.signIn, siteInfo: siteInfo, renewals: renewals) }
        while SettingsAPIStub.requests(for: Self.contentsEndpoint(token)).isEmpty { await Task.yield() }

        current.signOut()
        gate.open()

        await #expect(throws: CancellationError.self) { try await read.value }
        #expect(await renewals.count == 0)
    }

    @Test("a cancelled read ends with its lookup instead of asking for the course", .timeLimit(.minutes(1)))
    func cancelledLookup() async throws {
        let token = UUID().uuidString
        let held = HeldLookups()
        let service = MoodleSiteInfoService { _ in
            await held.arrive()
            return .init(userId: 42, functions: [], privateAccessKey: "K3Y")
        }
        let read = Task { try await Self.read(token, siteInfo: service) }
        while await held.calls == 0 { await Task.yield() }

        read.cancel()
        await held.open()

        await #expect(throws: CancellationError.self) { try await read.value }
        #expect(SettingsAPIStub.requests(for: Self.contentsEndpoint(token)).isEmpty)
    }

    @Test("browser sign-in sends no private token for a sign-in that ended during its lookup", .timeLimit(.minutes(1)))
    func autologinAfterSignOut() async throws {
        let token = UUID().uuidString
        let held = HeldLookups()
        let service = MoodleSiteInfoService { _ in
            await held.arrive()
            return .init(userId: 42, functions: [], privateAccessKey: nil)
        }
        let current = TestSignIn()
        let request = Task {
            try await MoodleAutologinService.requestKey(
                for: current.signIn, tokens: Self.tokens(token), privateToken: { "pr1vate" }, siteInfo: service,
                session: Self.session(), siteURL: Self.site
            )
        }
        while await held.calls == 0 { await Task.yield() }

        current.signOut()
        await held.open()

        await #expect(throws: CancellationError.self) { try await request.value }
        #expect(SettingsAPIStub.requests(for: Self.endpoint("tool_mobile_get_autologin_key", token)).isEmpty)
    }

    // MARK: - Redirects

    enum Caller: CaseIterable, Sendable { case attachment, picture, inlineImage }

    private static func download(
        _ url: URL, _ tokens: MoodleWebserviceClient.TokenSource, siteInfo: MoodleSiteInfoService, for signIn: SignIn = testSignIn
    ) async throws -> URL {
        let file = MoodleFile(name: "a", size: 8, url: url.absoluteString, mimeType: nil, modified: nil)
        return try await MoodleFileRequests.download(
            file, for: signIn, tokens: tokens, siteInfo: siteInfo, session: session(), siteURL: site
        ) { _ in }
    }

    private static func load(_ caller: Caller, _ url: URL, key: String?, for signIn: SignIn) async throws {
        let siteInfo = MoodleSiteInfoService { _ in .init(userId: 42, functions: [], privateAccessKey: key) }
        let tokens = tokens("t0k3n")
        switch caller {
        case .attachment:
            try FileManager.default.removeItem(at: await download(url, tokens, siteInfo: siteInfo, for: signIn))
        case .picture:
            _ = try await MoodleFileRequests.picture(
                url, for: signIn, tokens: tokens, siteInfo: siteInfo, session: session(), siteURL: site
            )
        case .inlineImage:
            _ = try await MoodleFileRequests.inlineImage(
                url, maxPixelSize: 100, for: signIn, tokens: tokens, accessKey: { _ in key }, session: session(), siteURL: site
            )
        }
    }

    private static func png() throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private struct Hop {
        let source: URL
        let first: URL
        let next: URL

        init(key: String?, to target: (String) -> String) throws {
            let path = "/\(UUID().uuidString)/user/icon/moove/f1"
            source = try #require(URL(string: "https://moodle-stub.invalid/webservice/pluginfile.php\(path)"))
            first = try #require(URL(string: "https://moodle-stub.invalid"
                + (key.map { "/tokenpluginfile.php/\($0)" } ?? "/webservice/pluginfile.php") + path))
            next = try #require(URL(string: target("/\(UUID().uuidString)/f1")))
        }
    }

    @Test("a redirect answered after an account switch is not followed", .timeLimit(.minutes(1)), arguments: Caller.allCases, [nil, "K3Y"])
    func redirectAfterSignOut(_ caller: Caller, key: String?) async throws {
        let hop = try Hop(key: key) { "https://moodle-stub.invalid/pluginfile.php\($0)" }
        let gate = SettingsAPIStub.ReplyGate()
        SettingsAPIStub.enqueue(.redirect(to: hop.next, gate: gate), for: hop.first)
        let current = TestSignIn()
        let load = Task { try await Self.load(caller, hop.source, key: key, for: current.signIn) }
        while SettingsAPIStub.requests(for: hop.first).isEmpty { await Task.yield() }

        current.signOut()
        gate.open()

        await #expect(throws: (any Error).self) { try await load.value }
        #expect(SettingsAPIStub.requests(for: hop.next).isEmpty)
    }

    @Test("a redirect to the keyed file script is followed with the request's own key", arguments: Caller.allCases)
    func ownKeyRedirect(_ caller: Caller) async throws {
        let hop = try Hop(key: "K3Y") { "https://moodle-stub.invalid/tokenpluginfile.php/K3Y\($0)" }
        SettingsAPIStub.enqueue(.redirect(to: hop.next), for: hop.first)
        SettingsAPIStub.enqueue(.init(statusCode: 200, body: try Self.png(), headerFields: ["Content-Type": "image/png"]), for: hop.next)

        try await Self.load(caller, hop.source, key: "K3Y", for: testSignIn)

        #expect(SettingsAPIStub.requests(for: hop.next).count == 1)
    }

    static let strayKeys: [(key: String?, base: String)] = [
        ("K3Y", "https://moodle-stub.invalid/tokenpluginfile.php/0THER"),
        (nil, "https://moodle-stub.invalid/tokenpluginfile.php/K3Y"),
        ("K3Y", "https://other.invalid/tokenpluginfile.php/K3Y"),
        ("K3Y", "https://other.invalid/files/k3y"),
        ("K3Y", "https://other.invalid/files/%4B3Y"),
        ("K3Y", "https://moodle-stub.invalid/tokenpluginfile.php/K3Y/K3Y"),
        ("K3Y", "https://moodle-stub.invalid/pluginfile.php/wstoken/abc"),
    ]

    @Test("a redirect holding any other key, or the key anywhere else, is refused", arguments: Caller.allCases, strayKeys)
    func strayKeyRedirect(_ caller: Caller, stray: (key: String?, base: String)) async throws {
        let hop = try Hop(key: stray.key) { stray.base + $0 }
        SettingsAPIStub.enqueue(.redirect(to: hop.next), for: hop.first)

        await #expect(throws: (any Error).self) { try await Self.load(caller, hop.source, key: stray.key, for: testSignIn) }

        #expect(SettingsAPIStub.requests(for: hop.first).count == 1)
        #expect(SettingsAPIStub.requests(for: hop.next).isEmpty)
    }

    @Test("an attachment and a picture still follow a redirect to another host without a credential", arguments: [Caller.attachment, .picture])
    func otherHostRedirect(_ caller: Caller) async throws {
        let hop = try Hop(key: "K3Y") { "https://files.invalid\($0)" }
        SettingsAPIStub.enqueue(.redirect(to: hop.next), for: hop.first)
        SettingsAPIStub.enqueue(.init(statusCode: 200, body: try Self.png(), headerFields: ["Content-Type": "image/png"]), for: hop.next)

        try await Self.load(caller, hop.source, key: "K3Y", for: testSignIn)

        #expect(SettingsAPIStub.requests(for: hop.next).count == 1)
    }
}
