import Foundation
import Testing
@testable import TigerDuck

/// The course evaluation pages as the school served them on 2026-12-15, with made-up course
/// numbers, names and teacher codes. `CourseEvaluationBodies.json` holds the bodies the proof of
/// concept built from the same pages, which posted every course of two accounts.
struct CourseEvaluationPagesTests {
    private final class Token {}

    private static func page(_ name: String) throws -> String {
        let url = try #require(Bundle(for: Token.self).url(forResource: name, withExtension: "html"))
        return try #require(String(data: Data(contentsOf: url), encoding: .utf8))
    }

    private static func list() throws -> CourseEvaluationList {
        try CourseEvaluationList.parse(page("CourseEvaluationList"), term: .final)
    }

    private struct Bodies: Decodable {
        let course_no: String
        let best: String
        let best_with_comment: String
    }

    private static func bodies() throws -> [String: Bodies] {
        let url = try #require(Bundle(for: Token.self).url(forResource: "CourseEvaluationBodies", withExtension: "json"))
        return try JSONDecoder().decode([String: Bodies].self, from: Data(contentsOf: url))
    }

    private static func form(_ name: String) throws -> CourseEvaluationForm {
        let expected = try #require(bodies()["\(name).html"])
        let course = try #require(list().courses.first { $0.courseNo == expected.course_no })
        return try CourseEvaluationForm.parse(page(name), term: .final, course: course)
    }

    @Test func theListGivesEachCourseItsSectionStateAndOpening() throws {
        let list = try Self.list()
        #expect(list.term == .final)
        #expect(list.courses.count == 9)
        #expect(list.courses.allSatisfy { $0.section == .general && !$0.isDone && $0.teacher == "教師" })
        let first = try #require(list.courses.first)
        #expect(first.courseNo == "CC9901101")
        #expect(first.name == "範例課程1")
        #expect(first.opening == .init(subKind: "0", givelessonteach: "T002"))
        #expect(list.token == "REDACTED-1")
    }

    /// The school lists a course withdrawn in the second drop period unchecked, without a link,
    /// with a fixed note, in Chinese on the English page too (seen 2026-12-16).
    @Test func aWithdrawnCourseIsListedWithoutAFormAndARowMissingOnlyItsLinkStillFails() throws {
        let page = try Self.page("CourseEvaluationList")
        let row = try #require(page.firstMatch(of: #/<tr>\s*<td class="center">CC9901101</td>.*?</tr>/#.dotMatchesNewlines()))
        let unlinked = String(row.output).replacing(#/<a .*?</a>/#.dotMatchesNewlines(), with: "")
        let noted = unlinked.replacing(#"<td class="center"></td>"#, with: #"<td class="center">二次退選</td>"#, maxReplacements: 1)
        let list = try CourseEvaluationList.parse(page.replacingCharacters(in: row.range, with: noted), term: .final)
        let course = try #require(list.courses.first { $0.courseNo == "CC9901101" })
        #expect(course.isWithdrawn && !course.isPending && !course.isDone)
        #expect(list.courses.filter(\.isPending).count == 8)
        #expect(throws: CourseEvaluationPageChanged.self) {
            try CourseEvaluationList.parse(page.replacingCharacters(in: row.range, with: unlinked), term: .final)
        }
        let otherNote = unlinked.replacing(#"<td class="center"></td>"#, with: #"<td class="center">停開</td>"#, maxReplacements: 1)
        #expect(throws: CourseEvaluationPageChanged.self) {
            try CourseEvaluationList.parse(page.replacingCharacters(in: row.range, with: otherNote), term: .final)
        }
    }

    @Test func theEnglishListReadsTheSame() throws {
        var page = try Self.page("CourseEvaluationList")
        let swaps = zip(CourseEvaluationRules.builtIn.list.headings[0], ["General Course", "Speech&#160;Course", "Research Projects Course", "Extramural Internship Courses"])
            .map { ("[\($0)]", "[\($1)]") }
            + zip(CourseEvaluationRules.builtIn.list.headers[0], CourseEvaluationRules.builtIn.list.headers[1]).filter { !$0.0.isEmpty }.map { (">\($0)</th>", ">\($1)</th>") }
        for (chinese, english) in swaps { page = page.replacingOccurrences(of: chinese, with: english) }
        #expect(try CourseEvaluationList.parse(page, term: .final).courses == Self.list().courses)
    }

    @Test func theEnglishListMarksAWithdrawnCourseByItsChineseNote() throws {
        let list = try CourseEvaluationList.parse(Self.page("CourseEvaluationListWithdrawnEnglish"), term: .final)
        let withdrawn = try #require(list.courses.first { $0.courseNo == "CC9903101" })
        #expect(withdrawn.isWithdrawn && !withdrawn.isPending && withdrawn.opening == nil)
        #expect(list.courses.count == 10 && list.courses.filter(\.isPending).count == 9)
    }

    @Test(arguments: [
        ("CourseEvaluationFormAEnglish", true), ("CourseEvaluationFormBEnglish", true), ("CourseEvaluationFormDEnglish", true),
        ("CourseEvaluationFormEEnglish", true), ("CourseEvaluationFormE", false),
        ("CourseEvaluationFormFEnglish", true), ("CourseEvaluationFormF", false),
        ("CourseEvaluationFormBZEnglish", true), ("CourseEvaluationFormAZ", false), ("CourseEvaluationFormCEnglish", true),
        ("CourseEvaluationFormGEnglish", true), ("CourseEvaluationFormG", false),
        ("CourseEvaluationFormSpeechEnglish", true), ("CourseEvaluationFormSpeech", false),
        ("CourseEvaluationFormProjectEnglish", true), ("CourseEvaluationFormProject", false),
    ])
    func oneTapFillsEveryLayoutReadLiveInEitherLanguage(_ name: String, english: Bool) throws {
        let course = try #require(Self.list().courses.first { $0.courseNo == "CC9901101" })
        let form = try CourseEvaluationForm.parse(Self.page(name), term: .final, course: course, english: english)
        #expect(form.unlisted.isEmpty && form.hasBestAnswers && form.isEnglish == english)
        let answers = form.bestAnswers(comment: english ? "None" : "無")
        #expect(form.isComplete(answers))
        let chosen = form.questions.compactMap { question in answers.choices[question.index].map { question.options[$0].label } }
        #expect(chosen.first.map { ["5(Agree)", "Never", "5(Excellent)", "5(Good)", "Strongly agree", "5(同意)", "優", "非常同意"].contains($0) } == true)
        if name.hasPrefix("CourseEvaluationFormE") {
            #expect(chosen.suffix(2) == (english ? ["No(stop here)", "No(stop here)"] : ["無", "無"]))
        }
    }

    @Test(arguments: [
        ("CourseEvaluationListSections", [3, 0, 1, 1]), ("CourseEvaluationListSectionsEnglish", [3, 0, 1, 1]),
        ("CourseEvaluationListSpeech", [9, 2, 0, 0]), ("CourseEvaluationListSpeechEnglish", [9, 2, 0, 0]),
    ])
    func everySectionIsReadInEitherLanguage(_ name: String, counts: [Int]) throws {
        let list = try CourseEvaluationList.parse(Self.page(name), term: .final)
        #expect(CourseEvaluationSection.allCases.map { section in list.courses.filter { $0.section == section }.count } == counts)
        #expect(list.courses.allSatisfy { $0.isDone })
    }

    @Test(arguments: [
        ("[一般課程]", "[一般]"),
        ("<th style=\"width: 100px;\">授課教師</th>", "<th style=\"width: 100px;\">老師</th>"),
        ("courseNo:'CC9901101'", "courseNo:'CC9901102'"),
        ("JudgeQuestion/ListJudge',{courseNo:'CC9901101'", "JudgeQuestion/ListMidJudge',{courseNo:'CC9901101'"),
        ("<td class=\"center\">CC9901101</td>", "<td class=\"center\">CC990110</td>"),
        ("<td class=\"center\">3</td>", ""),
        ("type=\"checkbox\" /></td>", "type=\"checkbox\" /><span checked=\"checked\"></span></td>"),
        ("post('/JudgeCourseServ/JudgeQuestion/ListJudge',{courseNo:'CC9901101'",
         "post( '/JudgeCourseServ/JudgeQuestion/ListJudge',{courseNo:'CC9901101'"),
    ])
    func aListThatChangedIsRefused(change: (String, String)) throws {
        let page = try Self.page("CourseEvaluationList")
        let changed = page.replacingOccurrences(of: change.0, with: change.1)
        #expect(changed != page)
        #expect(throws: CourseEvaluationPageChanged.self) { try CourseEvaluationList.parse(changed, term: .final) }
    }

    @Test func theDoneColumnReadsAttributeValuesAsHTMLDoes() throws {
        let page = try Self.page("CourseEvaluationList")
        let changed = page.replacingOccurrences(of: #"type="checkbox""#, with: #"type="CHECKBOX""#)
        #expect(changed != page)
        let list = try CourseEvaluationList.parse(changed, term: .final)
        #expect(list.courses.map(\.isDone) == (try Self.list()).courses.map(\.isDone))
    }

    @Test(arguments: ["CourseEvaluationFormA", "CourseEvaluationFormB", "CourseEvaluationFormC", "CourseEvaluationFormD"])
    func eachLayoutPostsWhatTheProofOfConceptPosted(name: String) throws {
        let expected = try #require(Self.bodies()["\(name).html"])
        let form = try Self.form(name)
        #expect(form.unknown.isEmpty && form.hasCaptcha && form.hasBestAnswers)
        #expect(form.body(form.bestAnswers(comment: ""), captcha: "1234") == expected.best)
        #expect(form.body(form.bestAnswers(comment: "無"), captcha: "1234") == expected.best_with_comment)
    }

    @Test func aQuestionTakesItsHeadingAndItsGroupsTitle() throws {
        let form = try Self.form("CourseEvaluationFormB")
        let first = try #require(form.questions.first)
        #expect(first.title == "1. 這門課我的出缺席狀況是：")
        #expect(first.section == "一、學生自我評估")
        #expect(first.options.first?.value == "從不缺課")
        let comment = try #require(form.questions.last)
        #expect(comment.kind == .text && comment.title.hasPrefix("2. 請寫下您對於修習這門課程"))
        #expect(comment.section == "三、建議")
    }

    @Test func anUnansweredOrBadlyCodedFormPostsNothing() throws {
        let form = try Self.form("CourseEvaluationFormA")
        var answers = form.bestAnswers(comment: "")
        #expect(form.body(answers, captcha: nil) == nil)
        #expect(form.body(answers, captcha: "12a4") == nil)
        #expect(form.body(answers, captcha: "12345") == nil)
        answers.choices[0] = nil
        #expect(form.body(answers, captcha: "1234") == nil)
        answers = form.bestAnswers(comment: String(repeating: "好", count: 299) + "\n")
        #expect(form.body(answers, captcha: "1234") == nil)
    }

    @Test(arguments: [
        ("<textarea cols=\"20\"", "<textarea required cols=\"20\""),
        ("<script src=\"/JudgeCourseServ/Scripts/jquery-3.3.1.js\"></script>",
         "<script src=\"/JudgeCourseServ/Scripts/jquery-3.3.1.js\"></script><script src=\"/x.js\"></script>"),
        ("rows=\"2\" style=\"width: 600px; height: 100px;\">\n", "rows=\"2\" style=\"width: 600px; height: 100px;\">\n無"),
        ("name=\"givelessonteach\" value=\"T002\"", "name=\"givelessonteach\" value=\"T003\""),
        ("name=\"captcha\"", "name=\"code\""),
        ("type=\"radio\" value=\"優\" />優", "type=\"radio\" value=\"優\" />良"),
        ("<button type=\"submit\"", "<button type=\"submit\" name=\"go\""),
        ("name=\"qs[0].Value\" type=\"radio\" value=\"良\"", "name=\"qs[0].Other\" type=\"radio\" value=\"良\""),
    ])
    func aFormThatChangedIsRefused(change: (String, String)) throws {
        let page = Markup.unixLines(try Self.page("CourseEvaluationFormA"))
        let changed = page.replacingOccurrences(of: change.0, with: change.1)
        #expect(changed != page)
        let course = try #require(Self.list().courses.first { $0.courseNo == "CC9901101" })
        #expect(throws: CourseEvaluationPageChanged.self) {
            try CourseEvaluationForm.parse(changed, term: .final, course: course)
        }
    }

    @Test func aNoticeTheRulesDoNotListIsReportedAndStillFilled() throws {
        let page = try Self.page("CourseEvaluationFormA").replacingOccurrences(of: "★特別注意：", with: "★ Notes:")
        let course = try #require(Self.list().courses.first { $0.courseNo == "CC9901101" })
        let form = try CourseEvaluationForm.parse(page, term: .final, course: course)
        #expect(form.unknown.isEmpty && form.hasBestAnswers)
        #expect(form.unlisted.count == 1 && form.unlisted[0].hasPrefix("notice ★ Notes:"))
    }

    @Test(arguments: [
        ("1.教師課前準備與授課內容", "1.教師課前準備不足"),
        // Another scale the app knows, on questions that use this one.
        ("type=\"radio\" value=\"可\" />可", "type=\"radio\" value=\"尚可\" />尚可"),
        ("id=\"qs_8__Value\" name=\"qs[8].Value\"", "id=\"qs_8__Value\" name=\"qs[8].Other\""),
    ])
    func aRewordedQuestionOrScaleIsAnsweredByHand(change: (String, String)) throws {
        let page = try Self.page("CourseEvaluationFormA")
        let changed = page.replacingOccurrences(of: change.0, with: change.1)
        #expect(changed != page)
        let course = try #require(Self.list().courses.first { $0.courseNo == "CC9901101" })
        let form = try CourseEvaluationForm.parse(changed, term: .final, course: course)
        #expect(!form.unknown.isEmpty && !form.hasBestAnswers)
        #expect(form.bestAnswers(comment: "無") == CourseEvaluationAnswers())
    }

    @Test func aNewlineCountsTwiceTowardTheTextLimit() {
        #expect(CourseEvaluationForm.wireLength("a\nb") == 4)
        #expect(CourseEvaluationForm.wireLength("a\r\nb") == 4)
        #expect(CourseEvaluationForm.wireLength("無") == 1)
    }

    @Test func theRejectedPagesSayWhatWasWrong() throws {
        #expect(CourseEvaluationOutcome.validationErrors(try Self.page("CourseEvaluationRejectCaptcha")) == ["0.圖形驗證碼有誤!"])
        let blank = CourseEvaluationOutcome.validationErrors(try Self.page("CourseEvaluationRejectBlank"))
        #expect(blank.count > 1 && blank.allSatisfy { $0.hasSuffix("未填寫!!") })
    }

    @Test func anOutcomeIsKnownOnlyFromTheListAfterThePost() throws {
        let before = try Self.list()
        let courseNo = "CS9902202"
        let doneRows = before.courses.map { course in
            course.courseNo == courseNo
                ? CourseEvaluationCourse(courseNo: course.courseNo, name: course.name, teacher: course.teacher,
                                         section: course.section, isDone: true, opening: nil)
                : course
        }
        let after = CourseEvaluationList(term: .final, courses: doneRows, token: before.token)
        let list = "/JudgeCourseServ/JudgeCourse/ListJudge?x=1"
        func judge(_ status: Int, _ location: String?, _ response: String, _ after: CourseEvaluationList) -> CourseEvaluationOutcome {
            .judge(status: status, location: location, response: response, before: before.doneByCourse, after: after, courseNo: courseNo)
        }
        #expect(judge(302, list, "", after) == .accepted)
        #expect(judge(302, "https://stuinfosys.ntust.edu.tw" + list, "", after) == .accepted)
        #expect(judge(302, "https://example.com" + list, "", after) == .unknown)
        #expect(judge(302, list, "", before) == .unknown)
        #expect(judge(200, nil, try Self.page("CourseEvaluationRejectCaptcha"), before) == .rejected(captcha: true))
        #expect(judge(200, nil, try Self.page("CourseEvaluationRejectBlank"), before) == .rejected(captcha: false))
        #expect(judge(200, nil, try Self.page("CourseEvaluationRejectCaptcha"), after) == .unknown)
        #expect(judge(500, nil, "", before) == .unknown)
    }

    @Test func theSharedFormEncodingMatchesABrowsers() {
        #expect(SSOForms.formBody([("qs[0].Value", "超過2 – 3小時以下"), ("a b", "x*y~")])
            == "qs%5B0%5D.Value=%E8%B6%85%E9%81%8E2+%E2%80%93+3%E5%B0%8F%E6%99%82%E4%BB%A5%E4%B8%8B&a+b=x%2Ay~")
    }

    @Test @MainActor func theCodeBoxTakesFourDigitsAndNothingElse() {
        #expect(CaptchaDigitsField.accepts("12", replacing: [NSRange(location: 2, length: 0)], with: "34"))
        #expect(!CaptchaDigitsField.accepts("12", replacing: [NSRange(location: 2, length: 0)], with: "345"))
        #expect(CaptchaDigitsField.accepts("1234", replacing: [NSRange(location: 0, length: 2)], with: "56"))
        #expect(CaptchaDigitsField.accepts("1234", replacing: [NSRange(location: 3, length: 1)], with: ""))
        for refused in ["a", "-", " ", "５", "١", "1.", "+1"] {
            #expect(!CaptchaDigitsField.accepts("", replacing: [NSRange(location: 0, length: 0)], with: refused), "\(refused)")
        }
        #expect(CaptchaDigitsField.accepts("1234", replacing: [NSRange(location: 0, length: 1), NSRange(location: 2, length: 1)], with: "9"))
    }
}
