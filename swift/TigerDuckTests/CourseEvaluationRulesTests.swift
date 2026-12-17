import Defaults
import Foundation
import Testing
@testable import TigerDuck

struct CourseEvaluationRulesTests {
    private final class Token {}

    private static func fixture(_ name: String, _ ext: String) throws -> Data {
        try Data(contentsOf: #require(Bundle(for: Token.self).url(forResource: name, withExtension: ext)))
    }

    private static func page(_ name: String) throws -> String {
        try #require(String(data: fixture(name, "html"), encoding: .utf8))
    }

    private static func rules(_ change: (inout [String: Any]) -> Void) throws -> CourseEvaluationRules {
        var document = try #require(JSONSerialization.jsonObject(with: fixture("CourseEvaluationRules", "json")) as? [String: Any])
        change(&document)
        return try JSONDecoder().decode(CourseEvaluationRules.self, from: JSONSerialization.data(withJSONObject: document))
    }

    private static func changing(_ part: String, _ key: String, to value: Any) -> (inout [String: Any]) -> Void {
        { document in
            var section = document[part] as? [String: Any] ?? [:]
            section[key] = value
            document[part] = section
        }
    }

    @Test func theBuiltInRulesAreTheBackendsDocument() throws {
        let served = try JSONDecoder().decode(CourseEvaluationRules.self, from: Self.fixture("CourseEvaluationRules", "json"))
        #expect(served == .builtIn)
        #expect(served.isUsable)
    }

    @Test func rulesTheReadersCannotGoByAreNotUsed() throws {
        let changes = [
            Self.changing("form", "best_options", to: [["options": ["優", "差"], "best": "好"]]),
            Self.changing("list", "headings", to: [["一般課程", "演講性質課程", "實務專題課程"]]),
            Self.changing("list", "headers", to: [[String]]()),
            Self.changing("form", "text_limit", to: 0),
            Self.changing("list", "withdrawn_notes", to: [""]),
            Self.changing("form", "check_attributes", to: CourseEvaluationRules.builtIn.form.checkAttributes.filter { $0 != "checked" }),
            Self.changing("form", "best_options", to: Array(repeating: ["options": ["優", "差"], "best": "優"], count: 2)),
            Self.changing("form", "best_options", to: [["options": ["會", "不會", "沒意見"], "best": "不會"]]),
            Self.changing("form", "best_checks", to: [["options": ["甲", "其他"], "checked": ["其他"]]]),
            Self.changing("form", "best_checks", to: [["options": ["甲", "乙"], "checked": ["丙"]]]),
            Self.changing("form", "layouts", to: ["summer": [String]()]),
            Self.changing("form", "best_options", to: [["options": ["1(Poor)", "2", "3", "4", "5(Excellent)"], "best": "1(Poor)"]]),
            { $0["schema"] = 2 },
        ]
        for change in changes {
            #expect(try !Self.rules(change).isUsable)
        }
    }

    @Test func aDocumentMissingAFieldDoesNotDecode() throws {
        #expect(throws: DecodingError.self) { try Self.rules { $0["form"] = nil } }
    }

    @Test func aLayoutTheRulesDoNotListIsReportedAndStillFilledWhenEveryQuestionIsKnown() throws {
        let list = try CourseEvaluationList.parse(Self.page("CourseEvaluationList"), term: .final)
        let course = try #require(list.courses.first { $0.courseNo == "CC9901101" })
        let rules = try Self.rules { document in
            var form = document["form"] as? [String: Any] ?? [:]
            form["layouts"] = ["final": ["s1.1 t2."], "midterm": []]
            document["form"] = form
        }
        let form = try CourseEvaluationForm.parse(Self.page("CourseEvaluationFormA"), term: .final, course: course, rules: rules)
        #expect(form.unknown.isEmpty && form.hasBestAnswers)
        #expect(form.unlisted.count == 1 && form.unlisted[0].hasPrefix("layout final s1.1 s1.2"))
    }

    @Test func aTermWithoutLayoutsIsAnsweredByHand() throws {
        let list = try CourseEvaluationList.parse(Self.page("CourseEvaluationList"), term: .final)
        let course = try #require(list.courses.first { $0.courseNo == "CC9901101" })
        let rules = try Self.rules { document in
            var form = document["form"] as? [String: Any] ?? [:]
            form["layouts"] = ["final": [String](), "midterm": [String]()]
            document["form"] = form
        }
        let form = try CourseEvaluationForm.parse(Self.page("CourseEvaluationFormA"), term: .final, course: course, rules: rules)
        #expect(form.unknown == ["no layouts final"] && !form.hasBestAnswers)
        #expect(form.bestAnswers(comment: "無") == CourseEvaluationAnswers())
    }

    @Test func aRuleAddedOnTheBackendMakesAChangedFormFillable() throws {
        let page = try Self.page("CourseEvaluationFormA").replacingOccurrences(of: "1.教師課前準備與授課內容", with: "1.教師課前準備與授課內容充實")
        let list = try CourseEvaluationList.parse(Self.page("CourseEvaluationList"), term: .final)
        let course = try #require(list.courses.first { $0.courseNo == "CC9901101" })
        let before = try CourseEvaluationForm.parse(page, term: .final, course: course)
        #expect(before.unknown == ["question 1.教師課前準備與授課內容充實 [\"優\", \"良\", \"可\", \"不佳\", \"差\"]"])
        #expect(!before.hasBestAnswers)

        let rules = try Self.rules { document in
            var form = document["form"] as? [String: Any] ?? [:]
            var questions = form["questions"] as? [String: Any] ?? [:]
            questions["1.教師課前準備與授課內容充實"] = ["優", "良", "可", "不佳", "差"]
            form["questions"] = questions
            document["form"] = form
        }
        let after = try CourseEvaluationForm.parse(page, term: .final, course: course, rules: rules)
        #expect(after.unknown.isEmpty && after.hasBestAnswers)
    }

    @Test func aMultipleChoiceIsFilledWithTheChecksTheRulesName() throws {
        let labels = ["講述", "討論", "實作", "其他"]
        let question = CourseEvaluationForm.Question(
            index: 0, title: "1. 本課程的教學方式", section: "", kind: .multiple,
            options: labels.map { CourseEvaluationForm.Option(label: $0, value: "true") }, hasText: true, fields: [:]
        )
        let controls = labels.indices.flatMap { position in [
            CourseEvaluationForm.Control(type: "checkbox", name: "qs[0].Options[\(position)].OIsChecked", value: "true", question: 0, position: position),
            CourseEvaluationForm.Control(type: "hidden", name: "qs[0].Options[\(position)].OIsChecked", value: "false", question: 0, position: nil),
        ] }
        func form(_ rules: CourseEvaluationRules) -> CourseEvaluationForm {
            CourseEvaluationForm(
                term: .midterm, courseNo: "CC9901101", controls: controls, questions: [question], hasCaptcha: false, isEnglish: false,
                unknown: rules.form.unknown(in: [question], controls: controls, term: .midterm), unseen: [], rules: rules.form
            )
        }
        #expect(!form(.builtIn).hasBestAnswers)
        let rules = try Self.rules { document in
            var form = document["form"] as? [String: Any] ?? [:]
            form["best_checks"] = [["options": labels, "checked": ["講述", "實作"]]]
            var layouts = form["layouts"] as? [String: Any] ?? [:]
            layouts["midterm"] = ["m1.1"]
            form["layouts"] = layouts
            var questions = form["questions"] as? [String: Any] ?? [:]
            questions["1. 本課程的教學方式"] = labels
            form["questions"] = questions
            document["form"] = form
        }
        let filled = form(rules).bestAnswers(comment: "無")
        #expect(form(rules).unknown.isEmpty && filled.checked == [0: [0, 2]] && form(rules).isComplete(filled))
        let body = try #require(form(rules).body(filled, captcha: nil))
        #expect(body.components(separatedBy: "=true").count - 1 == 2 && body.components(separatedBy: "=false").count - 1 == 4)
    }

    @Test func aFormIsPostedInTheLanguageItWasAskedForAndServedIn() throws {
        let chinese = try Self.page("CourseEvaluationFormA")
        let english = chinese.replacingOccurrences(of: "ntustLan=en-US", with: "ntustLan=zh-TW")
        let list = try CourseEvaluationList.parse(Self.page("CourseEvaluationList"), term: .final)
        let course = try #require(list.courses.first { $0.courseNo == "CC9901101" })
        #expect(try !CourseEvaluationForm.parse(chinese, term: .final, course: course, english: false).isEnglish)
        #expect(try CourseEvaluationForm.parse(english, term: .final, course: course, english: true).isEnglish)
        #expect(throws: CourseEvaluationPageChanged.self) {
            try CourseEvaluationForm.parse(chinese, term: .final, course: course, english: true)
        }
        #expect(throws: CourseEvaluationPageChanged.self) {
            try CourseEvaluationForm.parse(english, term: .final, course: course, english: false)
        }
        let both = chinese.replacingOccurrences(of: "</body>", with: #"<a href="/JudgeCourseServ/?ntustLan=zh-TW">中文</a></body>"#)
        #expect(throws: CourseEvaluationPageChanged.self) { try CourseEvaluationForm.parse(both, term: .final, course: course) }
        let commented = chinese.replacingOccurrences(of: "</body>", with: #"<!-- <a href="/JudgeCourseServ/?ntustLan=zh-TW"> --></body>"#)
        #expect(try !CourseEvaluationForm.parse(commented, term: .final, course: course).isEnglish)
    }

    @Test func aRenamedSectionIsReadOnceTheRulesNameIt() throws {
        let page = try Self.page("CourseEvaluationList").replacingOccurrences(of: "[演講性質課程]", with: "[演講課程]")
        #expect(throws: CourseEvaluationPageChanged.self) { try CourseEvaluationList.parse(page, term: .final) }
        let rules = try Self.rules(Self.changing("list", "headings", to: [["一般課程", "演講課程", "實務專題課程", "校外實習課程"]]))
        #expect(try CourseEvaluationList.parse(page, term: .final, rules: rules).courses.count
            == CourseEvaluationList.parse(Self.page("CourseEvaluationList"), term: .final).courses.count)
    }

    @Test func storedRulesAreUsedOnlyWhenTheReadersCanGoByThem() throws {
        let saved = Defaults[.courseEvaluationRules]
        defer { CourseEvaluationRulesStore.save(saved) }
        let other = try Self.rules(Self.changing("list", "withdrawn_notes", to: ["退選"]))
        CourseEvaluationRulesStore.save(.init(rules: other, etag: "\"a\""))
        #expect(CourseEvaluationRulesStore.current.rules == other && CourseEvaluationRulesStore.current.etag == "\"a\"")

        CourseEvaluationRulesStore.save(.init(rules: try Self.rules { $0["schema"] = 2 }, etag: "\"b\""))
        #expect(CourseEvaluationRulesStore.current.rules == .builtIn && CourseEvaluationRulesStore.current.etag == nil)
        CourseEvaluationRulesStore.endpointDidChange()
        #expect(CourseEvaluationRulesStore.current.rules == .builtIn && Defaults[.courseEvaluationRules] == nil)
    }
}

struct CourseEvaluationReportsTests {
    private static let token = #"<input name="__RequestVerificationToken" type="hidden" value=""#
    private static func page(token: String, rn: String) -> String {
        """
        <a href="#" class="nav-link">王小明</a> 王小明 同學
        <a href="/JudgeCourseServ/?ntustLan=en-US&amp;rn=\(rn)">English</a> 學號 b11015000
        \(Self.token)\(token)" />
        <input type='hidden' NAME='__RequestVerificationToken' value='\(token)'>
        <INPUT type="text" name="captcha" value="1234" maxlength="4" />
        <input name="courseNo" type="hidden" value="CC9901101" />
        <input name="qs[0].TitleNo" type="hidden" value="1" /><input name="qs[0].Options[1].OIsChecked" type="hidden" value="false" />
        <input name="SessionKey" type="hidden" value="\(token)" /><textarea name="qs[2].Value">\(token) < \(token)</textarea>
        <input type="text" name="email" value="\(token)@example.edu"><input type="hidden" data-note="a > b" name="Key" value="\(token)">
        <input data-type="radio" type="hidden" name="Other" value="\(token)">
        <script src="/JudgeCourseServ/Scripts/jquery-3.3.1.js"></script><script>\(Self.knownScript)</script>
        <script type="text/javascript">var key = "\(token)";</script>
        <textarea data-note="a > b" placeholder='\(token)' name="qs[3].Value">\(token)</textarea>
        <form data-request-verification-token="\(token)" action="/JudgeCourseServ/JudgeCourse/Save"><a href="/Fill?RN=\(rn)">Fill</a>
        <span title="&#29579;&#23567;&#26126;">&#x738b;&#x5c0f;&#x660e;</span>
        <script>var box = $('<textarea>');</script><textarea name="qs[4].Value">\(token)</textarea><input name="subKind" type="hidden" value="0" />
        <script src="/x.js?sessionKey=\(token)" data-session="\(token)"></script><script>var k = "\(token)";
        """
    }

    private static let knownScript = CourseEvaluationRules.builtIn.form.inlineScripts[0]

    @Test func aTextBoxLeftOpenIsEmptiedToTheEndOfThePage() {
        let page = #"<p>a</p><textarea name="qs[3].Value">abc-1 < b"#
        #expect(CourseEvaluationReports.redacted(page, studentId: "", name: "") == #"<p>a</p><textarea name="qs[3].Value"></textarea>"#)
    }

    @Test func aReportedPageLeavesOutTheSessionAndTheStudentAndReadsTheSameOnEveryVisit() throws {
        let name = try #require(CourseEvaluationReports.studentName(in: Self.page(token: "abc-1-session-token", rn: "6HWRZ")))
        let first = CourseEvaluationReports.redacted(Self.page(token: "abc-1-session-token", rn: "6HWRZ"), studentId: "B11015000", name: name)
        let second = CourseEvaluationReports.redacted(Self.page(token: "xyz-2-session-token", rn: "Q9P0A"), studentId: "B11015000", name: name)
        #expect(first == second)
        #expect(first == """
            <a href="#" class="nav-link">STUDENT_NAME</a> STUDENT_NAME 同學
            <a href="/JudgeCourseServ/?ntustLan=en-US&amp;rn=">English</a> 學號 STUDENT_ID
            <input type="hidden" name="__RequestVerificationToken" value="">
            <input type="hidden" name="__RequestVerificationToken" value="">
            <input type="text" name="captcha" maxlength value="">
            <input name="courseNo" type="hidden" value="CC9901101" />
            <input name="qs[0].TitleNo" type="hidden" value="1" /><input name="qs[0].Options[1].OIsChecked" type="hidden" value="false" />
            <input type="hidden" name="SessionKey" value=""><textarea name="qs[2].Value"></textarea>
            <input type="text" name="email" value=""><input type="hidden" name="Key" data-note value="">
            <input type="hidden" name="Other" data-type value="">
            <script src="/JudgeCourseServ/Scripts/jquery-3.3.1.js"></script><script>\(Self.knownScript)</script>
            <script type></script>
            <textarea data-note placeholder name="qs[3].Value"></textarea>
            <form data-request-verification-token="" action="/JudgeCourseServ/JudgeCourse/Save"><a href="/Fill?RN=">Fill</a>
            <span title="STUDENT_NAME">STUDENT_NAME</span>
            <script></script><textarea name="qs[4].Value"></textarea><input name="subKind" type="hidden" value="0" />
            <script src="/x.js" data-session></script><script></script>
            """)
    }

    @Test func aPageWithoutTheMenusNameIsNotSent() {
        #expect(CourseEvaluationReports.studentName(in: "<p>學號 B11015000</p>") == nil)
        #expect(CourseEvaluationReports.studentName(in: ##"<a href="#" class="nav-link"> </a>"##) == nil)
    }

    @Test func problemsFitTheBackendsLimits() {
        let lines = CourseEvaluationReports.lines(["a\nb\u{7F}c", String(repeating: "優", count: 400)] + Array(repeating: "x", count: 70))
        #expect(lines.count == 64)
        #expect(lines[0] == "abc")
        #expect(lines[1].unicodeScalars.count == 300)
    }

    @Test func eachSentPageIsRememberedOnceAndOnlyTheLatestAreKept() {
        let pages = (0..<200).map(String.init)
        #expect(CourseEvaluationReports.remembering("5", in: pages).last == "5")
        #expect(CourseEvaluationReports.remembering("5", in: pages).count == 200)
        #expect(CourseEvaluationReports.remembering("new", in: pages) == Array(pages.dropFirst()) + ["new"])
    }
}

struct SchoolLanguageCookieTests {
    private static let service = URL.knownGood("https://stuinfosys.ntust.edu.tw/JudgeCourseServ/")
    private static let score = URL.knownGood("https://stuinfosys.ntust.edu.tw/StuScoreQueryServ/StuScoreQuery/DisplayAll")

    private static func siteWide(_ value: String) throws -> HTTPCookie {
        try #require(HTTPCookie(properties: [.name: "ntustLan", .value: value, .domain: ".ntust.edu.tw", .path: "/"]))
    }

    private static func languages(in jar: HTTPCookieStorage, at url: URL) -> [String] {
        (jar.cookies(for: url) ?? []).filter { $0.name == "ntustLan" }.map(\.value)
    }

    @Test func englishGoesToTheServiceAloneAndChineseTakesNoCookie() throws {
        let jar = try #require(URLSessionConfiguration.ephemeral.httpCookieStorage)
        jar.setCookie(try Self.siteWide("zh-TW"))
        NTUSTSessionManager.useLanguage(english: true, at: Self.service, in: jar)
        #expect(Self.languages(in: jar, at: Self.service.appending(path: "JudgeCourse/ListJudge")) == ["en-US"])
        #expect(Self.languages(in: jar, at: Self.score).isEmpty)

        NTUSTSessionManager.useLanguage(english: false, at: Self.service, in: jar)
        #expect(Self.languages(in: jar, at: Self.service).isEmpty)
    }

    @Test func aLaunchKeepsSSOAndChineseCookiesAlone() throws {
        let jar = try #require(URLSessionConfiguration.ephemeral.httpCookieStorage)
        let sso = try #require(HTTPCookie(properties: [.name: "AuthServer", .value: "x", .domain: ".ntust.edu.tw", .path: "/"]))
        let service = try #require(HTTPCookie(properties: [
            .name: "JudgeCourseServ", .value: "x", .domain: "stuinfosys.ntust.edu.tw", .path: "/",
        ]))
        for cookie in [sso, service, try Self.siteWide("en-US")] { jar.setCookie(cookie) }
        NTUSTSessionManager.dropAtLaunch(from: jar)
        #expect(jar.cookies?.map(\.name) == ["AuthServer"])

        jar.setCookie(try Self.siteWide("zh-TW"))
        NTUSTSessionManager.dropAtLaunch(from: jar)
        #expect(Self.languages(in: jar, at: Self.score) == ["zh-TW"])
    }

    @Test func onlyAChineseSiteWideCookieStays() throws {
        let jar = try #require(URLSessionConfiguration.ephemeral.httpCookieStorage)
        jar.setCookie(try Self.siteWide("en-US"))
        NTUSTSessionManager.keepSitesChinese(in: jar)
        #expect(Self.languages(in: jar, at: Self.score).isEmpty)

        jar.setCookie(try Self.siteWide("zh-TW"))
        NTUSTSessionManager.keepSitesChinese(in: jar)
        NTUSTSessionManager.useLanguage(english: false, at: Self.service, in: jar)
        #expect(Self.languages(in: jar, at: Self.score) == ["zh-TW"])
    }
}
