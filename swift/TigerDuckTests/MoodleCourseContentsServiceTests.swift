import Foundation
import os
import Testing
@testable import TigerDuck

struct MoodleCourseContentsServiceTests {
    private static let site = URL(string: "https://moodle-stub.invalid")!

    private static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        return URLSession(configuration: config)
    }

    private static func endpoint(_ function: String, token: String) -> URL {
        URL(string: "https://moodle-stub.invalid/webservice/rest/server.php"
            + "?moodlewsrestformat=json&wsfunction=\(function)&wstoken=\(token)")!
    }

    private static func answer(_ body: String, function: String, token: String) {
        SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(body.utf8)), for: endpoint(function, token: token))
    }

    private static let fileBase = "https://moodle2.ntust.edu.tw/webservice/pluginfile.php"

    static let contents = #"""
    [
      {"id": 100, "name": "General", "visible": 1, "summary": "", "summaryformat": 1, "section": 0,
       "hiddenbynumsections": 0, "uservisible": true, "modules": [
        {"id": 9101, "url": "https://moodle2.ntust.edu.tw/mod/resource/view.php?id=9101", "name": "Syllabus",
         "instance": 301, "contextid": 31, "visible": 1, "uservisible": true, "modname": "resource",
         "modplural": "Files", "indent": 0, "noviewlink": false, "completion": 0, "dates": [],
         "contents": [
           {"type": "file", "filename": "syllabus.pdf", "filepath": "/", "filesize": 204800,
            "fileurl": "https://moodle2.ntust.edu.tw/webservice/pluginfile.php/31/mod_resource/content/2/syllabus.pdf?forcedownload=1",
            "timecreated": 1788000000, "timemodified": 1788100000, "sortorder": 1, "mimetype": "application/pdf",
            "isexternalfile": false, "userid": 3, "author": "Teacher", "license": "unknown"},
           {"type": "file", "filename": "logo.png", "filepath": "/", "filesize": 1024,
            "fileurl": "https://moodle2.ntust.edu.tw/webservice/pluginfile.php/31/mod_resource/content/2/logo.png?forcedownload=1",
            "timecreated": 1788000000, "timemodified": 1788000000, "sortorder": 0, "mimetype": "image/png",
            "isexternalfile": false}
         ]},
        {"id": 9102, "name": "Welcome", "instance": 302, "visible": 1, "uservisible": true, "modname": "label"}
      ]},
      {"id": 101, "name": "Week 1 &amp; 2", "visible": 1, "summary": "", "section": 1, "uservisible": true, "modules": [
        {"id": 9201, "url": "https://moodle2.ntust.edu.tw/mod/url/view.php?id=9201", "name": "HTTP reading",
         "instance": 401, "visible": 1, "uservisible": true, "modname": "url",
         "contents": [
           {"type": "url", "filename": "HTTP reading", "filepath": null, "filesize": 0,
            "fileurl": "https://developer.mozilla.org/en-US/docs/Web/HTTP", "timecreated": null,
            "timemodified": 1788200000, "sortorder": null, "userid": null, "author": null, "license": null}
         ]},
        {"id": 9202, "name": "Odd link", "instance": 402, "visible": 1, "uservisible": true, "modname": "url",
         "contents": [{"type": "url", "filename": "Odd link", "filesize": 0, "fileurl": "javascript:alert(1)"}]},
        {"id": 9203, "name": "Homework 1", "instance": 403, "visible": 1, "uservisible": true, "modname": "assign"},
        {"id": 9204, "name": "Q&A", "instance": 404, "visible": 1, "uservisible": true, "modname": "forum"}
      ]},
      {"id": 102, "name": "Week 3", "visible": 1, "summary": "", "section": 2, "uservisible": true, "modules": [
        {"id": 9301, "name": "Lab 1 &lt;files&gt;", "instance": 501, "visible": 1, "uservisible": true,
         "modname": "folder", "contents": [
           {"type": "file", "filename": "lab1-spec.pdf", "filepath": "/", "filesize": 1153434,
            "fileurl": "https://moodle2.ntust.edu.tw/webservice/pluginfile.php/32/mod_folder/content/4/lab1-spec.pdf?forcedownload=1",
            "timemodified": 1788300000, "mimetype": "application/pdf"},
           {"type": "file", "filename": "starter.zip", "filepath": "/code/", "filesize": 2411724,
            "fileurl": "https://moodle2.ntust.edu.tw/webservice/pluginfile.php/32/mod_folder/content/4/code/starter.zip?forcedownload=1",
            "timemodified": 1788300100, "mimetype": "application/zip"},
           {"type": "file", "filename": "format.docx", "filepath": "/", "filesize": 49152,
            "fileurl": "https://moodle2.ntust.edu.tw/webservice/pluginfile.php/32/mod_folder/content/4/format.docx?forcedownload=1",
            "timemodified": 1788300200,
            "mimetype": "application/vnd.openxmlformats-officedocument.wordprocessingml.document"}
         ]},
        {"id": 9302, "name": "Locked slides", "instance": 502, "visible": 1, "uservisible": false, "modname": "resource"},
        {"id": 9303, "name": "Empty folder", "instance": 503, "visible": 1, "uservisible": true, "modname": "folder",
         "contents": []},
        {"id": 9304, "name": "Gone file", "instance": 504, "visible": 1, "uservisible": true, "modname": "resource"}
      ]},
      {"id": 103, "name": "Week 4", "visible": 1, "summary": "", "section": 3, "uservisible": true, "modules": [
        {"id": 9401, "name": "Note", "instance": 601, "visible": 1, "uservisible": true, "modname": "label"}
      ]},
      {"id": 104, "name": "Restricted", "visible": 1, "summary": "", "section": 4, "uservisible": false, "modules": [
        {"id": 9501, "name": "Answers", "instance": 701, "visible": 1, "uservisible": true, "modname": "resource",
         "contents": [{"type": "file", "filename": "answers.pdf", "filepath": "/", "filesize": 10,
           "fileurl": "https://moodle2.ntust.edu.tw/webservice/pluginfile.php/35/mod_resource/content/1/answers.pdf",
           "timemodified": 1788400000, "mimetype": "application/pdf"}]}
      ]}
    ]
    """#

    @Test("materials ask for the course and keep Moodle's section order")
    func materialsRequest() async throws {
        let token = UUID().uuidString
        Self.answer(Self.contents, function: MoodleCourseContentsService.contentsFunction, token: token)

        let materials = try await MoodleCourseContentsService.materials(
            courseId: 20119, token: token, session: Self.session(), siteURL: Self.site
        )

        let request = try #require(SettingsAPIStub.requests(
            for: Self.endpoint(MoodleCourseContentsService.contentsFunction, token: token)
        ).first)
        #expect(SettingsAPIStub.bodyData(from: request).flatMap { String(data: $0, encoding: .utf8) } == "wstoken=\(token)&courseid=20119")
        #expect(materials.sections.map(\.id) == [100, 101, 102])
        #expect(materials.sections.map(\.name) == ["General", "Week 1 & 2", "Week 3"])
        #expect(materials.sections.map(\.number) == [0, 1, 2])
    }

    @Test("materials cached without section numbers still load")
    func cachedWithoutNumbers() throws {
        let cached = Data(#"{"sections": [{"id": 101, "name": "Week 1", "materials": []}]}"#.utf8)

        let materials = try JSONDecoder().decode(MoodleCourseMaterials.self, from: cached)

        #expect(materials.sections.map(\.id) == [101])
        #expect(materials.sections.first?.number == nil)
    }

    @Test("only files, folders and links an account can open are kept, and a section with none of them is not")
    func materialsKeepWhatOpens() async throws {
        let token = UUID().uuidString
        Self.answer(Self.contents, function: MoodleCourseContentsService.contentsFunction, token: token)

        let materials = try await MoodleCourseContentsService.materials(
            courseId: 20119, token: token, session: Self.session(), siteURL: Self.site
        )

        #expect(materials.sections.map { $0.materials.map(\.id) } == [[9101], [9201], [9301]])
        let syllabus = try #require(materials.sections.first?.materials.first)
        #expect(syllabus.name == "Syllabus")
        #expect(syllabus.module == "resource")
        #expect(syllabus.instance == 301)
        #expect(syllabus.content == .file(MoodleFile(
            name: "syllabus.pdf", size: 204_800,
            url: "\(Self.fileBase)/31/mod_resource/content/2/syllabus.pdf?forcedownload=1",
            mimeType: "application/pdf", modified: Date(timeIntervalSince1970: 1_788_100_000), path: "/"
        )))
        let link = try #require(materials.sections[1].materials.first)
        #expect(link.content == .link(URL(string: "https://developer.mozilla.org/en-US/docs/Web/HTTP")!))
        let folder = try #require(materials.sections[2].materials.first)
        #expect(folder.name == "Lab 1 <files>")
        guard case .folder(let files) = folder.content else {
            Issue.record("a folder decodes as one")
            return
        }
        #expect(files.map(\.name) == ["lab1-spec.pdf", "starter.zip", "format.docx"])
        #expect(files.map(\.path) == ["/", "/code/", "/"])
    }

    static let pageText = #"""
    [
      {"id": 200, "name": "Week 1", "visible": 1, "section": 1, "uservisible": true,
       "summary": "<p>Read chapter 1 before class.</p>", "modules": [
        {"id": 9601, "name": "Slides", "instance": 801, "visible": 1, "uservisible": true, "modname": "resource",
         "contents": [{"type": "file", "filename": "w1.pdf", "filepath": "/", "filesize": 10,
           "fileurl": "https://moodle2.ntust.edu.tw/webservice/pluginfile.php/36/mod_resource/content/1/w1.pdf",
           "timemodified": 1788500000, "mimetype": "application/pdf"}]},
        {"id": 9602, "name": "Quiz moved", "instance": 802, "visible": 1, "uservisible": true, "modname": "label",
         "description": "<p>The quiz moves to <a href=\"https://moodle2.ntust.edu.tw/pluginfile.php/37/a.pdf?token=SECRET1\">Friday</a>.</p>"},
        {"id": 9603, "name": "Map", "instance": 803, "visible": 1, "uservisible": true, "modname": "label",
         "description": "<img src=\"https://moodle2.ntust.edu.tw/tokenpluginfile.php/KEY123/37/mod_label/intro/map.png\" alt=\"\">"},
        {"id": 9604, "name": "Hidden note", "instance": 804, "visible": 0, "uservisible": true, "modname": "label",
         "description": "<p>Only some see this.</p>"},
        {"id": 9605, "name": "Restricted note", "instance": 805, "visible": 1, "uservisible": true, "modname": "label",
         "availabilityinfo": "Not available unless: you belong to Group A", "description": "<p>Group A only.</p>"},
        {"id": 9606, "name": "Empty", "instance": 806, "visible": 1, "uservisible": true, "modname": "label",
         "description": "<p> </p>"}
      ]},
      {"id": 201, "name": "Week 2", "visible": 1, "section": 2, "uservisible": true,
       "summary": "<p>No class this week.</p>", "modules": []},
      {"id": 202, "name": "Week 3", "visible": 1, "section": 3, "uservisible": true, "summary": "", "modules": []}
    ]
    """#

    private static func pageTextMaterials() async throws -> MoodleCourseMaterials {
        let token = UUID().uuidString
        Self.answer(Self.pageText, function: MoodleCourseContentsService.contentsFunction, token: token)
        return try await MoodleCourseContentsService.materials(
            courseId: 20119, token: token, session: Self.session(), siteURL: Self.site
        )
    }

    @Test("a label is a text item at its place among the files, a section summary comes with its section, and a section of text alone stays")
    func labelsAndSummaries() async throws {
        let materials = try await Self.pageTextMaterials()

        #expect(materials.sections.map(\.id) == [200, 201])
        #expect(materials.sectionNames?.map(\.id) == [200, 201, 202])
        let week = materials.sections[0]
        #expect(week.materials.map(\.id) == [9601, 9602, 9603, 9604, 9605])
        #expect(week.summary?.text == "Read chapter 1 before class.")
        #expect(materials.sections[1].materials.isEmpty)
        #expect(materials.sections[1].summary?.text == "No class this week.")
        guard case .text(let quiz) = week.materials[1].content else {
            Issue.record("a label decodes as text")
            return
        }
        #expect(quiz.text == "The quiz moves to Friday.")
        #expect(quiz.hasRichContent && !quiz.hasImage)
        #expect(materials.count == 7)
    }

    @Test("a label of media alone lists its kinds once each in order, a known video host being a video and any other embed a website", arguments: [
        (#"<iframe src="https://www.youtube.com/embed/abc"></iframe>"#, [MoodlePageMedia.video]),
        (#"<iframe src="https://player.vimeo.com/video/1"></iframe><img src="https://moodle2.ntust.edu.tw/pluginfile.php/1/a.png">"#, [.video, .image]),
        (#"<iframe src="https://docs.google.com/forms/d/e/x/viewform?embedded=true"></iframe>"#, [.website]),
        (#"<img src="https://a.example/1.png"><video src="https://a.example/v.mp4"></video><img src="https://a.example/2.png">"#, [.image, .video]),
        (#"<object data="https://notyoutube.com/x"></object><embed src="https://youtu.be/x">"#, [.website, .video]),
    ])
    func mediaKinds(_ html: String, _ kinds: [MoodlePageMedia]) throws {
        let text = try #require(MoodlePageText.decoded(html: html, in: nil, visible: true, reportable: false))

        #expect(text.text.isEmpty)
        #expect(text.media == kinds)
        #expect(text.hasRichContent)
    }

    @Test("a label of nothing to show is not listed")
    func nothingToShow() {
        #expect(MoodlePageText.decoded(html: "<p>&nbsp;</p>", in: nil, visible: true, reportable: false) == nil)
    }

    @Test("an image-only label keeps its image and no text")
    func imageOnlyLabel() async throws {
        let materials = try await Self.pageTextMaterials()

        guard case .text(let map) = materials.sections[0].materials[2].content else {
            Issue.record("an image label decodes as text")
            return
        }
        #expect(map.text.isEmpty)
        #expect(map.hasImage && map.hasRichContent)
        #expect(map.html.contains("https://moodle2.ntust.edu.tw/pluginfile.php/37/mod_label/intro/map.png"))
    }

    @Test("a hidden or restricted label still shows but gets no report version; a visible one and a summary do")
    func reportable() async throws {
        let materials = try await Self.pageTextMaterials()
        let week = materials.sections[0]
        let versions = week.materials.compactMap { material -> String?? in
            guard case .text(let text) = material.content else { return nil }
            return .some(text.reportVersion)
        }

        #expect(versions.map { $0 != nil } == [true, true, false, false])
        #expect(week.summary?.reportVersion != nil)
    }

    @Test("the stored materials hold no token, access key or the HTML as Moodle sent it")
    func storedWithoutCredentials() async throws {
        let materials = try await Self.pageTextMaterials()

        let stored = try #require(String(data: JSONEncoder().encode(materials), encoding: .utf8))
        for secret in ["SECRET1", "KEY123", "tokenpluginfile", "token="] {
            #expect(!stored.contains(secret), "\(secret) is stored")
        }
    }

    @Test("a label or summary still holding the account's token or access key is left out, and a link loses its user information")
    func credentialValues() async throws {
        let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let json = #"""
        [{"id": 300, "name": "Week 1", "visible": 1, "section": 1, "uservisible": true,
          "summary": "<p>Code TOKEN</p>", "modules": [
           {"id": 9701, "name": "Nested", "instance": 901, "visible": 1, "uservisible": true, "modname": "label",
            "description": "<a href=\"https://example.com/r?u=https%3A%2F%2Fmoodle2.ntust.edu.tw%2Fpluginfile.php%2F1%2Fa.pdf%3Ftoken%3DTOKEN\">Notes</a>"},
           {"id": 9702, "name": "Key", "instance": 902, "visible": 1, "uservisible": true, "modname": "label",
            "description": "<p>Key KEYVALUE9</p>"},
           {"id": 9703, "name": "Site", "instance": 903, "visible": 1, "uservisible": true, "modname": "label",
            "description": "<a href=\"https://user:pw@example.com/x\">Site</a>"}
         ]}]
        """#.replacingOccurrences(of: "TOKEN", with: token)
        Self.answer(json, function: MoodleCourseContentsService.contentsFunction, token: token)

        let materials = try await MoodleCourseContentsService.materials(
            courseId: 20120, token: token, accessKey: "KEYVALUE9", session: Self.session(), siteURL: Self.site
        )

        let section = try #require(materials.sections.first)
        #expect(section.summary == nil)
        #expect(section.materials.map(\.id) == [9703])
        let stored = try #require(String(data: JSONEncoder().encode(materials), encoding: .utf8))
        for secret in [token, "KEYVALUE9", "user:pw"] {
            #expect(!stored.contains(secret), "\(secret) is stored")
        }
    }

    @Test("materials a previous release cached, with no text, still load")
    func previousReleaseCache() throws {
        let cached = Data(#"""
        {"sections": [{"id": 101, "name": "Week 1", "number": 1, "materials": [
          {"id": 9201, "instance": 401, "module": "url", "name": "HTTP reading",
           "content": {"link": {"_0": "https://developer.mozilla.org/en-US/docs/Web/HTTP"}}}
        ]}]}
        """#.utf8)

        let materials = try JSONDecoder().decode(MoodleCourseMaterials.self, from: cached)

        #expect(materials.sections.first?.summary == nil)
        #expect(materials.sections.first?.materials.first?.content == .link(URL(string: "https://developer.mozilla.org/en-US/docs/Web/HTTP")!))
    }

    private struct VersionCases: Decodable {
        struct Case: Decodable {
            let name: String
            let section_number: Int
            let section_name: String
            let visible: Bool
            let html: String
            let version: String
        }

        let cases: [Case]
        let same_version: [[String]]
    }

    @Test("report versions match the file shared with the backend")
    func sharedVersions() throws {
        let url = try #require(Bundle(for: SettingsAPIStub.self).url(forResource: "MoodlePageTextVersions", withExtension: "json"))
        let vectors = try JSONDecoder().decode(VersionCases.self, from: Data(contentsOf: url))

        for vector in vectors.cases {
            let place = MoodleSectionPlace(number: vector.section_number, name: vector.section_name)
            #expect(MoodlePageText.reportVersion(of: vector.html, in: place, visible: vector.visible) == vector.version, "\(vector.name)")
        }
        let versions = Dictionary(uniqueKeysWithValues: vectors.cases.map { ($0.name, $0.version) })
        for group in vectors.same_version {
            #expect(Set(group.compactMap { versions[$0] }).count == 1, "\(group)")
        }
    }

    @Test("the count is every row the page lists, with each file of a folder on its own")
    func materialsCount() async throws {
        let token = UUID().uuidString
        Self.answer(Self.contents, function: MoodleCourseContentsService.contentsFunction, token: token)

        let materials = try await MoodleCourseContentsService.materials(
            courseId: 20119, token: token, session: Self.session(), siteURL: Self.site
        )

        #expect(materials.count == 5)
        #expect(MoodleCourseMaterials(sections: []).count == 0)
    }

    @Test("site info keeps the private access key file URLs take, and none when it is missing or empty")
    func siteInfoAccessKey() async throws {
        let token = UUID().uuidString
        Self.answer(
            #"{"sitename": "Moodle", "userid": 42, "userprivateaccesskey": "0123456789abcdef0123456789abcdef"}"#,
            function: "core_webservice_get_site_info", token: token
        )
        let bare = UUID().uuidString
        Self.answer(#"{"sitename": "Moodle", "userid": 7}"#, function: "core_webservice_get_site_info", token: bare)
        let empty = UUID().uuidString
        Self.answer(
            #"{"sitename": "Moodle", "userid": 7, "userprivateaccesskey": ""}"#,
            function: "core_webservice_get_site_info", token: empty
        )

        let info = try await MoodleSiteInfoService.fetchSiteInfo(token: token, session: Self.session(), siteURL: Self.site)
        #expect(info.privateAccessKey == "0123456789abcdef0123456789abcdef")
        let bareInfo = try await MoodleSiteInfoService.fetchSiteInfo(token: bare, session: Self.session(), siteURL: Self.site)
        #expect(bareInfo.privateAccessKey == nil)
        let emptyInfo = try await MoodleSiteInfoService.fetchSiteInfo(token: empty, session: Self.session(), siteURL: Self.site)
        #expect(emptyInfo.privateAccessKey == nil)
    }

    @Test("a file's view goes out only under the account that opened it, after the token wait")
    func viewWaitsForTheTokenUnderItsAccount() async throws {
        let token = UUID().uuidString
        let endpoint = Self.endpoint("mod_resource_view_resource", token: token)
        Self.answer(#"{"status":true,"warnings":[]}"#, function: "mod_resource_view_resource", token: token)
        let material = MoodleMaterial(
            id: 9101, instance: 301, module: "resource", name: "Syllabus",
            content: .link(URL(string: "https://moodle-stub.invalid/mod/resource/view.php?id=9101")!)
        )
        let current = TestSignIn()
        let gate = ManualSleeper()
        let renewing = MoodleWebserviceClient.TokenSource(
            stored: { nil },
            renew: { _ in
                await gate.sleep(for: .seconds(1))
                return token
            }
        )
        let event = Task {
            try await MoodleCourseAPI.logMaterialView(
                material, for: current.signIn, tokens: renewing, session: Self.session(), siteURL: Self.site
            )
        }
        try await gate.waitUntilArmed()
        current.signOut()
        await gate.fire()

        await #expect(throws: CancellationError.self) { try await event.value }
        #expect(SettingsAPIStub.requests(for: endpoint).isEmpty)

        try await MoodleCourseAPI.logMaterialView(
            material, for: testSignIn, tokens: .init(stored: { token }, renew: { _ in token }),
            session: Self.session(), siteURL: Self.site
        )
        #expect(SettingsAPIStub.requests(for: endpoint).count == 1)
    }

    @Test("an inline image goes out only under the account that opened it, after the token wait")
    func inlineImageAfterSignOut() async throws {
        let token = UUID().uuidString
        let current = TestSignIn()
        let gate = ManualSleeper()
        let renewing = MoodleWebserviceClient.TokenSource(
            stored: { nil },
            renew: { _ in
                await gate.sleep(for: .seconds(1))
                return token
            }
        )
        let source = try #require(URL(string: "https://moodle-stub.invalid/pluginfile.php/37/mod_label/intro/a.png"))
        let sent = try #require(URL(string: "https://moodle-stub.invalid/webservice/pluginfile.php/37/mod_label/intro/a.png"))
        let image = Task {
            try await MoodleCourseAPI.inlineImage(
                source, maxPixelSize: 10, for: current.signIn, tokens: renewing, accessKey: { _ in nil },
                session: Self.session(), siteURL: Self.site
            )
        }
        try await gate.waitUntilArmed()
        current.signOut()
        await gate.fire()

        await #expect(throws: CancellationError.self) { try await image.value }
        #expect(SettingsAPIStub.requests(for: sent).isEmpty)
    }

    @Test("an image whose sign-in ended neither reads nor renews a token")
    func inlineImageNoRenewalAfterSignOut() async throws {
        let current = TestSignIn()
        let renewals = OSAllocatedUnfairLock(initialState: 0)
        let tokens = MoodleWebserviceClient.TokenSource(
            stored: { nil },
            renew: { _ in
                renewals.withLock { $0 += 1 }
                return UUID().uuidString
            }
        )
        current.signOut()
        let source = try #require(URL(string: "https://moodle-stub.invalid/pluginfile.php/37/mod_label/intro/a.png"))

        await #expect(throws: CancellationError.self) {
            try await MoodleCourseAPI.inlineImage(
                source, maxPixelSize: 10, for: current.signIn, tokens: tokens, accessKey: { _ in nil },
                session: Self.session(), siteURL: Self.site
            )
        }
        #expect(renewals.withLock { $0 } == 0)
    }

    @Test("an image source that carries a credential or is no site file asks for no token or key")
    func inlineImageRefusedSource() async throws {
        let current = TestSignIn()
        let asked = OSAllocatedUnfairLock(initialState: 0)
        let tokens = MoodleWebserviceClient.TokenSource(
            stored: {
                asked.withLock { $0 += 1 }
                return nil
            },
            renew: { _ in
                asked.withLock { $0 += 1 }
                return UUID().uuidString
            }
        )
        for source in [
            "https://moodle-stub.invalid/pluginfile.php/37/mod_label/intro/a.png?token=abc",
            "https://moodle-stub.invalid/webservice/rest/server.php?wsfunction=x",
            "https://elsewhere.invalid/pluginfile.php/37/a.png",
        ] {
            let url = try #require(URL(string: source))
            await #expect(throws: MoodleWebserviceError.self) {
                try await MoodleCourseAPI.inlineImage(
                    url, maxPixelSize: 10, for: current.signIn, tokens: tokens, accessKey: { _ in
                        asked.withLock { $0 += 1 }
                        return nil
                    },
                    session: Self.session(), siteURL: Self.site
                )
            }
        }
        #expect(asked.withLock { $0 } == 0)
    }

    @Test("a Materials read stays in memory when its key lookup fails or answers an unusable key, and only then")
    func materialsKeyStates() async throws {
        let unusable = MoodleSiteInfoService.SiteInfo(userId: 1, functions: [], privateAccessKey: nil, hasUnusableKey: true)
        let cases: [(MoodleSiteInfoService.SiteInfo?, Bool)] = [
            (unusable, true),
            (nil, true),
            (.init(userId: 1, functions: [], privateAccessKey: nil), false),
            (.init(userId: 1, functions: [], privateAccessKey: "0123456789abcdef"), false),
        ]
        for (info, staysInMemory) in cases {
            let token = UUID().uuidString
            Self.answer(#"[{"id": 1, "name": "Week 1", "section": 1, "summary": "", "modules": []}]"#,
                        function: MoodleCourseContentsService.contentsFunction, token: token)
            let materials = try await MoodleCourseAPI.materials(
                courseId: 20121, token: token,
                siteInfo: { _ in try info ?? { throw MoodleWebserviceError.malformedResponse(detail: "site info") }() },
                session: Self.session(), siteURL: Self.site
            )
            #expect(materials.staysInMemory == staysInMemory)
        }
    }

    private actor HeldLookups {
        private(set) var calls = 0
        private var opened = false
        private var waiting: [CheckedContinuation<Void, Never>] = []

        func arrive() async {
            calls += 1
            if !opened { await withCheckedContinuation { waiting.append($0) } }
        }

        func open() {
            opened = true
            waiting.forEach { $0.resume() }
            waiting = []
        }
    }

    @Test("a site information lookup sends nothing for an ended sign-in and caches nothing once its sign-in ends", .timeLimit(.minutes(1)))
    func siteInfoAfterSignOut() async throws {
        let held = HeldLookups()
        let service = MoodleSiteInfoService { _ in
            await held.arrive()
            return .init(userId: 1, functions: [], privateAccessKey: "k3y")
        }
        let token = UUID().uuidString

        await #expect(throws: CancellationError.self) { try await service.privateAccessKey(token: token, for: endedTestSignIn) }
        #expect(await held.calls == 0)

        let current = TestSignIn()
        let pending = Task { try await service.privateAccessKey(token: token, for: current.signIn) }
        while await held.calls == 0 { await Task.yield() }
        current.signOut()
        await held.open()
        await #expect(throws: CancellationError.self) { try await pending.value }

        #expect(try await service.privateAccessKey(token: token, for: testSignIn) == "k3y")
        #expect(await held.calls == 2)
    }

    @Test("an answer that arrives after the cache was cleared is not cached", .timeLimit(.minutes(1)))
    func siteInfoAfterInvalidation() async throws {
        let held = HeldLookups()
        let service = MoodleSiteInfoService { _ in
            await held.arrive()
            return .init(userId: 7, functions: [], privateAccessKey: nil)
        }
        let token = UUID().uuidString

        let pending = Task { try await service.userId(token: token) }
        while await held.calls == 0 { await Task.yield() }
        await service.invalidateCache()
        await held.open()
        #expect(try await pending.value == 7)

        #expect(try await service.userId(token: token) == 7)
        #expect(await held.calls == 2)
    }

    @Test("the value check reads any case, text with a stray percent sign and an encoded section name")
    func credentialForms() async throws {
        let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let encoded = token.map { String(format: "%%%02X", $0.asciiValue ?? 0) }.joined()
        let json = #"""
        [{"id": 300, "name": "Week ENCODED", "visible": 1, "section": 1, "uservisible": true, "modules": [
           {"id": 9701, "name": "Upper", "instance": 901, "visible": 1, "uservisible": true, "modname": "label",
            "description": "<p>UPPER</p>"},
           {"id": 9702, "name": "Stray", "instance": 902, "visible": 1, "uservisible": true, "modname": "label",
            "description": "<p>95% done ENCODED</p>"},
           {"id": 9703, "name": "Kept", "instance": 903, "visible": 1, "uservisible": true, "modname": "label",
            "description": "<p>Week notes</p>"}
         ]}]
        """#.replacingOccurrences(of: "UPPER", with: token.uppercased()).replacingOccurrences(of: "ENCODED", with: encoded)
        Self.answer(json, function: MoodleCourseContentsService.contentsFunction, token: token)

        let materials = try await MoodleCourseContentsService.materials(
            courseId: 20120, token: token, accessKey: "KEYVALUE9", session: Self.session(), siteURL: Self.site
        )

        let section = try #require(materials.sections.first)
        #expect(section.materials.map(\.id) == [9703])
        #expect(MoodleCredentialScrub.decodedForms(section.name).allSatisfy { !$0.lowercased().contains(token) })
    }

    @Test("materials read without the private access key are shown but never written to disk")
    @MainActor
    func uncheckedMaterialsStayInMemory() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = TestCache(
            cacheDir: root.appendingPathComponent("cache", isDirectory: true),
            persistentDir: root.appendingPathComponent("persistent", isDirectory: true)
        ).moodle
        let feed = MoodleFeed<MoodleCourseMaterials>(
            cacheName: "courses/1/materials", ttl: 60,
            context: MoodleCacheContext(account: "B11399001", cache: cache, signIn: testSignIn)
        )
        var unchecked = MoodleCourseMaterials(sections: [MoodleMaterialSection(id: 300, name: "Week 1", materials: [], number: 1)])
        unchecked.staysInMemory = true

        await feed.refresh { unchecked }

        #expect(feed.value?.sections.map(\.id) == [300])
        #expect(cache.loadMoodleData(MoodleCourseMaterials.self, name: "courses/1/materials", account: "B11399001") == nil)

        await feed.refresh { MoodleCourseMaterials(sections: unchecked.sections) }
        #expect(cache.loadMoodleData(MoodleCourseMaterials.self, name: "courses/1/materials", account: "B11399001") != nil)
    }
}
