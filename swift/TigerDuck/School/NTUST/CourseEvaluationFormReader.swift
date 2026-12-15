import Foundation

/// Reads the answer form as the school's page lays it out: a question is its six hidden fields, then
/// its controls, with the heading above them as its title.
nonisolated struct CourseEvaluationFormReader {
    private typealias Known = CourseEvaluationKnownPage

    private enum Collecting {
        case title
        case option
    }

    private struct Control {
        var type: String
        var name: String
        var value: String
        var title: String
        var section: String
        var label = ""
    }

    let term: CourseEvaluationTerm
    private(set) var inFormSeen = false
    private var inForm = false
    private var inScript = false
    private var controls: [Control] = []
    private var scripts: [String] = []
    private var inline: [String] = []
    private var checks: [String] = []
    private var headings: [String] = []
    private var loose = ""
    private var buffer: String?
    private var collecting: Collecting?
    private var labelStart = 0


    init(term: CourseEvaluationTerm) {
        self.term = term
    }

    mutating func read(_ event: Markup.Event) {
        switch event {
        case .start(let tag, let attributes): start(tag, attributes)
        case .end(let tag): end(tag)
        case .text(let text):
            buffer? += text
            if inForm && !inScript { loose += text }
        }
    }

    private mutating func start(_ tag: String, _ a: [String: String]) {
        if tag == "script" {
            if let source = a["src"], !source.isEmpty { scripts.append(source) } else { inScript = true; buffer = "" }
            return
        }
        if tag == "form", a["action"] == term.submitPath {
            inForm = true
            inFormSeen = true
            let enctype = a["enctype"]
            if a["method"]?.lowercased() != "post" || (enctype != nil && enctype != "application/x-www-form-urlencoded") {
                checks.append("form method")
            }
        }
        guard inForm else {
            if a.keys.contains(where: { $0.hasPrefix("on") }) { checks.append("<\(tag)> handler outside the form") }
            return
        }
        noteChecks(tag, a)
        let classes = (a["class"] ?? "").split(separator: " ")
        if tag == "h5" || (tag == "label" && classes.contains("control")) {
            collecting = tag == "label" ? .title : nil
            buffer = ""
        } else if tag == "label" {
            collecting = .option
            buffer = ""
            labelStart = controls.count
        } else if ["input", "textarea", "select"].contains(tag), let name = a["name"], !name.isEmpty {
            let type = tag != "input" ? tag : (a["type"].flatMap { $0.isEmpty ? nil : $0 } ?? "text").lowercased()
            if type == "hidden" && name.hasSuffix("].Kind") {
                headings = []
                loose = ""
            }
            controls.append(Control(
                type: type, name: name, value: a["value"] ?? "",
                title: headings.last ?? Markup.collapsed(loose),
                section: headings.count > 1 ? headings[0] : ""
            ))
            if tag == "textarea" { buffer = "" }
        }
    }

    private mutating func noteChecks(_ tag: String, _ a: [String: String]) {
        var found = Set(a.keys.filter { Known.checkAttributes.contains($0) || $0.hasPrefix("data-val") || $0.hasPrefix("on") })
        if tag == "input" && a["type"] == "checkbox" { found.subtract(["data-val", "data-val-required"]) }
        if tag == "button" && a["type"] == "button" && a["onclick"] == "refreshCaptcha()" { found.remove("onclick") }
        if tag == "input", a["id"] == "captchaInput", a["maxlength"] == "4",
           a["name"] == (term == .final ? "captcha" : nil) {
            found.remove("maxlength")
        }
        if tag == "button", let name = a["name"], !name.isEmpty { found.insert("name") }
        if !found.isEmpty { checks.append("<\(tag) \(a["name"] ?? "")> \(found.sorted())") }
    }

    private mutating func end(_ tag: String) {
        if tag == "script" && inScript {
            inline.append(Markup.collapsed(buffer ?? ""))
            inScript = false
            buffer = nil
            return
        }
        if tag == "form" { inForm = false }
        guard let text = buffer else { return }
        if tag == "textarea", !controls.isEmpty {
            controls[controls.count - 1].value = text.hasPrefix("\n") ? String(text.dropFirst()) : text
            buffer = nil
        } else if tag == "h5" || (tag == "label" && collecting == .title) {
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { headings.append(Markup.collapsed(text)) }
            buffer = nil
            collecting = nil
        } else if tag == "label" && collecting == .option {
            if let last = controls[labelStart...].lastIndex(where: { $0.type == "checkbox" || $0.type == "radio" }) {
                controls[last].label = Markup.collapsed(text)
            }
            buffer = nil
            collecting = nil
        }
    }

    func form(course: CourseEvaluationCourse, html: String) throws -> CourseEvaluationForm {
        var problems = checks
        problems += scripts.filter { !Known.scripts.contains($0) }.map { "script \($0)" }
        problems += inline.filter { $0 != Known.inlineScript }.map { "inline script \($0.prefix(60))" }

        struct Draft {
            var title = ""
            var section = ""
            var type = "text"
            var fields: [String: String] = [:]
            var options: [CourseEvaluationForm.Option] = []
            var hasText = false
        }
        var drafts: [Int: Draft] = [:]
        var built: [CourseEvaluationForm.Control] = []
        for control in controls {
            guard let match = control.name.wholeMatch(of: #/qs\[(\d+)\]\.(?:Options\[(\d+)\]\.)?(\w+)/#),
                  let index = Int(match.output.1) else {
                built.append(.init(type: control.type, name: control.name, value: control.value, question: nil, position: nil))
                continue
            }
            var draft = drafts[index] ?? Draft()
            var position: Int?
            if control.type == "hidden" && match.output.2 == nil {
                draft.fields[String(match.output.3)] = control.value
            } else {
                if draft.title.isEmpty { (draft.title, draft.section) = (control.title, control.section) }
                switch control.type {
                case "checkbox", "radio":
                    // Every option of a choice posts under the question's one answer name.
                    if control.type == "radio" && (match.output.2 != nil || match.output.3 != "Value") {
                        problems.append("choice \(control.name)")
                    }
                    draft.type = control.type == "checkbox" ? "multiple" : "single"
                    position = draft.options.count
                    draft.options.append(.init(label: control.label, value: control.value))
                case "textarea":
                    draft.hasText = true
                case "hidden" where match.output.3 == "OIsChecked":
                    break
                default:
                    problems.append("control \(control.type) \(control.name)")
                }
            }
            drafts[index] = draft
            built.append(.init(type: control.type, name: control.name, value: control.value, question: index, position: position))
        }

        let allowed = Known.formKeys.union(term == .final ? ["captcha"] : [])
        let plain = controls.map(\.name).filter { $0.wholeMatch(of: #/qs\[.*/#) == nil }
        if plain.contains(where: { !allowed.contains($0) }) || Set(plain).count != plain.count {
            problems.append("fields \(plain)")
        }
        let typesByName = Dictionary(grouping: controls, by: \.name).mapValues { $0.map(\.type) }
        let repeated = typesByName.filter { $0.value.count > 1 && Set($0.value) != ["radio"] && $0.value != ["checkbox", "hidden"] }
        if !repeated.isEmpty { problems.append("repeated fields \(repeated.keys.sorted())") }
        if controls.contains(where: { ($0.type == "textarea" || $0.type == "text") && !$0.value.isEmpty }) {
            problems.append("text boxes arrive filled in")
        }
        let captchas = controls.filter { $0.name == "captcha" }
        if term == .final && (captchas.count != 1 || captchas.first?.type != "text") { problems.append("no captcha box") }

        let params = Dictionary(controls.filter { Known.formKeys.contains($0.name) }.map { ($0.name, $0.value) }) { first, _ in first }
        if params["courseNo"] != course.courseNo || params["subKind"] != course.opening?.subKind
            || params["givelessonteach"] != course.opening?.givelessonteach {
            problems.append("hidden fields differ from the list's")
        }

        let indexes = drafts.keys.sorted()
        if indexes != Array(0..<indexes.count) { problems.append("question indexes") }
        var section = ""
        var questions: [CourseEvaluationForm.Question] = []
        for index in indexes {
            guard let draft = drafts[index] else { continue }
            if Set(draft.fields.keys) != Known.hiddenKeys { problems.append("qs[\(index)] hidden fields") }
            if !draft.section.isEmpty { section = draft.section }
            let kind: CourseEvaluationForm.Kind = switch draft.type {
            case "single": .single
            case "multiple": .multiple
            default: .text
            }
            questions.append(.init(
                index: index, title: draft.title, section: section, kind: kind,
                options: draft.options, hasText: draft.hasText, fields: draft.fields
            ))
        }
        let shared = Set(questions.map { [$0.fields["Kind"] ?? "", $0.fields["SubKind"] ?? "", $0.fields["Semester"] ?? ""] })
        if let only = shared.first, shared.count == 1 {
            if only[0] != (term == .final ? "1" : "0") || only[1] != course.opening?.subKind || only[2].wholeMatch(of: #/[0-9]{4}/#) == nil {
                problems.append("Kind/SubKind/Semester \(only)")
            }
        } else {
            problems.append("questions differ in Kind/SubKind/Semester")
        }
        let prefix = term == .final ? String(course.courseNo.prefix(2)) : ""
        if questions.contains(where: { $0.fields["CourseNo"] != (($0.fields["TitleNo"] ?? "").hasPrefix("X") ? "XX" : prefix) }) {
            problems.append("CourseNo values")
        }
        if term == .final && questions.contains(where: { $0.options.contains { $0.label != $0.value } }) {
            problems.append("an option shows text other than the value it posts")
        }
        if questions.isEmpty { problems.append("no questions") }
        guard problems.isEmpty else { throw CourseEvaluationPageChanged(problems: problems) }

        let layout = questions.map { question in
            let type = switch question.kind {
            case .single: "s"
            case .multiple: "m"
            case .text: "t"
            }
            let title = (question.fields["TitleNo"] ?? "").trimmingCharacters(in: .whitespaces)
            let number = (question.fields["QuestionNo"] ?? "").trimmingCharacters(in: .whitespaces)
            return "\(type)\(title).\(number)"
        }.joined(separator: " ")
        let notices = Set(html.matches(of: #/<h4 class="alert-heading">(.*?)</h4>\s*<p class="mb-1">(.*?)</p>/#.dotMatchesNewlines())
            .map { Markup.text(String($0.output.1) + " " + String($0.output.2)) })
        // The menu links to the other language, so a Chinese page offers English.
        let isChinese = html.contains("ntustLan=en-US")
        let isKnown = term == .final && isChinese && Known.finalLayouts.contains(layout)
            && !notices.isEmpty && notices.isSubset(of: Known.finalNotices)
            && questions.allSatisfy { Known.finalQuestions[$0.title] == $0.options.map(\.value) }
            && built.allSatisfy { control in
                control.type == "hidden" || control.question.map { control.name == "qs[\($0)].Value" } ?? true
            }

        return CourseEvaluationForm(
            term: term, courseNo: course.courseNo, controls: built, questions: questions,
            hasCaptcha: !captchas.isEmpty, isKnown: isKnown
        )
    }
}

/// What the school's evaluation pages held when this app's answers were checked against them. A
/// form with anything else is not posted, and one tap fills only the layouts and notices listed.
nonisolated enum CourseEvaluationKnownPage {
    static let scripts: Set<String> = Set(
        ["jquery-3.3.1.js", "bootstrap.min.js", "modernizr-2.8.3.js", "jquery.blockUI.js", "bootstrap-notify.min.js"]
            .map { "/JudgeCourseServ/Scripts/" + $0 }
    )
    static let inlineScript = "function refreshCaptcha() { var captchaImage = document.getElementById(\"captchaImage\"); "
        + "captchaImage.src = '/JudgeCourseServ/Captcha/GenerateCaptcha' + '?t=' + new Date().getTime(); }"
    /// Attributes that check, prefill or reroute what a browser posts; any `on` handler counts too.
    static let checkAttributes: Set<String> = [
        "required", "maxlength", "minlength", "pattern", "min", "max", "disabled", "readonly",
        "checked", "selected", "form", "formaction", "formmethod", "formenctype", "formnovalidate",
    ]
    static let formKeys: Set<String> = ["__RequestVerificationToken", "courseNo", "givelessonteach", "subKind"]
    static let hiddenKeys: Set<String> = ["Kind", "SubKind", "Semester", "CourseNo", "TitleNo", "QuestionNo"]
    /// Each final layout, as question type and `TitleNo.QuestionNo`.
    static let finalLayouts: Set<String> = [
        "s1.1 s1.2 s1.3 s1.4 s1.5 s1.6 s1.7 s1.8 t2.",
        "s1.1 s1.2 s1.3 s2.4 s2.5 s2.6 s2.7 s3.8 t3.9",
        "s1.1 s1.2 s1.3 s2.4 s2.5 s2.6 s2.7 s3.8 t3.9 sX.1 sX.2 tX.3",
        "s1.1 s1.2 s1.3 s1.4 s1.5 s1.6 s1.7 s1.8 s1.9 s1.10 t2.",
    ]
    /// Each final question by its title, with the option values it offers: one tap fills a form only
    /// when every question reads as checked, so a reworded question or a moved scale is answered by hand.
    static let finalQuestions: [String: [String]] = {
        let fiveGood = ["優", "良", "可", "不佳", "差"]
        let fiveFair = ["優", "良", "尚可", "不佳", "差"]
        let fiveBetter = ["優", "佳", "可", "不佳", "差"]
        let fiveWorst = ["優", "佳", "可", "差", "劣"]
        var questions: [String: [String]] = [
            "1. 這門課我的出缺席狀況是：": ["從不缺課", "缺課1-2次", "缺課3-4次", "缺課5-9次", "缺課10次 (含) 以上"],
            "2. 我每週平均花多少時間進行本課程的課外學習 (預習或複習或其他相關學習活動)？":
                ["0小時", "1小時以內 (包含1小時)", "超過1- 2小時以下", "超過2 – 3小時以下", "超過3 - 4小時以下", "超過4小時"],
            "3. 本課程的學習活動對我很有幫助。": ["非常同意", "同意", "普通", "不同意", "非常不同意"],
            "1. 根據這門課程的學習經驗，您會不會推薦這位老師給其他同學?": ["會", "不會", "沒意見"],
            "我有話對老師說-感言或建議:": [],
            "2. 請寫下您對於修習這門課程的整體想法或具建設性的建議。(例如在課程中學習到最多/最深刻的部份、本課程需要改善之處、或者其他正向的意見。)": [],
            "針對業界師資協同教學授課部分，請填寫您的意見及建議": [],
            "二、其他具體評語或建議：": [],
        ]
        for title in [
            "1.教師課前準備與授課內容", "2.教學進度及份量與上課所用教材的適切", "3.課堂上與學生的互動",
            "4.教師之教學引起學生的學習興趣", "5.教師教學的認真程度", "6.教師的專業知識及擔任本課程之適切性",
            "7.修讀這門課程的收穫", "8.考試秩序(無作弊情形)",
        ] { questions[title] = fiveGood }
        for title in [
            "1. 教師態度認真，在教學過程中顯示其熱忱。", "2. 本課程內容充實，組織完善。",
            "3. 教師的教學方式與表達良好，有助於學生理解。", "4. 考試的秩序 (無作弊情形)。",
        ] { questions[title] = fiveFair }
        for title in ["1.業界師資安排之適切性", "2.業界師資協同教學有助於學生實務知識及技能之提升"] {
            questions[title] = fiveBetter
        }
        for title in [
            "1. 任課教師教學準備工作", "2. 任課教學所編教學大鋼", "3. 任課教師教學內容", "4. 任課教師上課內容進度控制",
            "5. 任課教師動作示範說明", "6. 任課教師教學方法及評量方式", "7. 任課教師回答學生之問題與解決說明",
            "8. 任課教師對本課程之專業知識", "9. 任課教師的教學敬業精神", "10. 任課教師對待學生之態度",
        ] { questions[title] = fiveWorst }
        return questions
    }()
    private static let finalNotice = "★特別注意： 1.題目中若有問及『助教』或『實習設備』，但所修習課程並無『助教』或『實習設備』，"
        + "則該題可省略不勾選；若不小心勾選且存檔，則該題不予列計。 "
        + "2.為維持教學品質,請同學提供正向教學建言,請勿填寫謾罵言語及人身攻擊字眼。 "
        + "3.問答題，每題輸入以300字(中英文)為限。 4.輸入完教學評量問卷後，請點選問卷左下角之『儲存問卷結果』。"
    static let finalNotices: Set<String> = [
        finalNotice,
        finalNotice + " 本評估結果將提供為改進本教學之參考，請各位同學依據本學期個人之感受，據實填寫無需具名，謝謝您的合作。",
    ]
}
