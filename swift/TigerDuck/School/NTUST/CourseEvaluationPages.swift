import Foundation

/// A course evaluation page that differs from the ones these parsers were written against. Nothing
/// is posted from such a page: the school saves a post once and offers no way to change it.
nonisolated struct CourseEvaluationPageChanged: Error, Equatable {
    let problems: [String]
}

extension CourseEvaluationTerm {
    static let origin = "https://stuinfosys.ntust.edu.tw"

    var listPath: String {
        self == .final ? "/JudgeCourseServ/JudgeCourse/ListJudge" : "/JudgeCourseServ/JudgeCourse/ListMidJudge"
    }

    var formPath: String {
        self == .final ? "/JudgeCourseServ/JudgeQuestion/ListJudge" : "/JudgeCourseServ/JudgeQuestion/ListMidJudge"
    }

    var submitPath: String {
        self == .final ? "/JudgeCourseServ/JudgeQuestion/EditJudge" : "/JudgeCourseServ/JudgeQuestion/EditMidJudge"
    }

    init?(listPath path: String) {
        switch path {
        case Self.final.listPath: self = .final
        case Self.midterm.listPath: self = .midterm
        default: return nil
        }
    }
}

extension CourseEvaluationSection {
    /// The list's headings in page order, in each language the school serves the page in.
    static let headings = [
        ["一般課程", "演講性質課程", "實務專題課程", "校外實習課程"],
        ["General Course", "Speech Course", "Research Projects Course", "Extramural Internship Courses"],
    ]
}

extension CourseEvaluationList {
    static let headers = [
        ["課程代碼", "課程名稱", "是否已填寫", "授課教師", "學分數", "選/必", "全半學年", "備註說明", ""],
        ["Course Number", "Course Title", "Writed", "Faculty", "Credits",
         "Required Curriculum / Elective Curriculum", "Half / Full Semester", "Note", ""],
    ]

    static func parse(_ page: String, term: CourseEvaluationTerm) throws -> CourseEvaluationList {
        let html = Markup.withoutComments(Markup.unixLines(page))
        let headingMatches = html.matches(of: #/</span>\[(.*?)\]</h2>/#)
        let headings = headingMatches.map { Markup.text(String($0.output.1)) }
        guard CourseEvaluationSection.headings.contains(headings) else {
            throw CourseEvaluationPageChanged(problems: ["sections \(headings)"])
        }
        var problems: [String] = []
        let heads = html.matches(of: #/<thead>(.*?)</thead>/#.dotMatchesNewlines()).map { head in
            String(head.output.1).matches(of: #/<th[^>]*>(.*?)</th>/#.dotMatchesNewlines())
                .map { Markup.text(String($0.output.1)) }
        }
        if heads.isEmpty || heads.contains(where: { !headers.contains($0) }) { problems.append("headers") }
        let tokens = html.matches(of: #/<input[^>]*name="__RequestVerificationToken"[^>]*value="([^"]*)"/#)
            .map { Markup.unescape(String($0.output.1)) }
        if tokens.count != headings.count || tokens.contains(where: \.isEmpty) {
            problems.append("\(tokens.count) tokens for \(headings.count) tables")
        }
        var courses: [CourseEvaluationCourse] = []
        for row in html.matches(of: #/<tr>(.*?)</tr>/#.dotMatchesNewlines()) {
            let cells = String(row.output.1).matches(of: #/<td class="center">(.*?)</td>/#.dotMatchesNewlines())
                .map { String($0.output.1) }
            guard cells.count >= 3 else { continue }
            let courseNo = cells[0].trimmingCharacters(in: .whitespacesAndNewlines)
            guard cells.count == 9, courseNo.wholeMatch(of: #/[A-Z0-9]{9}/#) != nil,
                  let heading = headingMatches.lastIndex(where: { $0.range.lowerBound < row.range.lowerBound }),
                  let section = CourseEvaluationSection(rawValue: heading) else {
                problems.append("row \(courses.count)")
                continue
            }
            let links = String(row.output.1).matches(
                of: #/post\('([^']*)',\{courseNo:'([^']*)',subKind:'([^']*)',givelessonteach:'([^']*)'\}\)/#
            )
            let state = Self.doneState(cells[2])
            let isDone = state == true
            let posts = String(row.output.1).components(separatedBy: "post(").count - 1
            // The school keeps a course withdrawn in the second drop period on the list, unchecked,
            // with no link and this note, in Chinese on the English page too.
            let isWithdrawn = !isDone && links.isEmpty && Markup.text(cells[7]) == "二次退選"
            if state == nil || links.count > 1 || posts != links.count || (isDone == (links.count == 1) && !isWithdrawn) {
                problems.append("\(courseNo) has \(links.count) links, done \(String(describing: state))")
            }
            let opening = links.first.map { CourseEvaluationCourse.Opening(subKind: String($0.output.3), givelessonteach: String($0.output.4)) }
            if let link = links.first, link.output.1 != term.formPath || link.output.2 != courseNo {
                problems.append("\(courseNo) opens another form")
            }
            courses.append(CourseEvaluationCourse(
                courseNo: courseNo, name: Markup.text(cells[1]), teacher: Markup.text(cells[3]),
                section: section, isDone: isDone, opening: opening
            ))
        }
        if html.matches(of: #/<tr[\s>]/#).count != courses.count + heads.count { problems.append("rows this parser skipped") }
        if Set(courses.map(\.courseNo)).count != courses.count { problems.append("a course listed twice") }
        guard problems.isEmpty, let token = tokens.first else { throw CourseEvaluationPageChanged(problems: problems) }
        return CourseEvaluationList(term: term, courses: courses, token: token)
    }

    private static func doneState(_ cell: String) -> Bool? {
        let events = Markup.events(cell).filter {
            if case .text(let text) = $0 { !text.allSatisfy(\.isWhitespace) } else { true }
        }
        guard events.count == 1, case .start("input", let attributes) = events[0],
              attributes["type"]?.lowercased() == "checkbox", attributes["disabled"] != nil,
              Set(attributes.keys).isSubset(of: ["type", "disabled", "checked", "class"]) else { return nil }
        return attributes["checked"] != nil
    }
}

extension CourseEvaluationForm {
    /// The form posted as a browser posts it, every hidden field echoed as served.
    func body(_ answers: CourseEvaluationAnswers, captcha: String?) -> String? {
        guard isComplete(answers), hasCaptcha == (captcha != nil),
              captcha.map({ $0.wholeMatch(of: #/[0-9]{4}/#) != nil }) ?? true else { return nil }
        var pairs: [(name: String, value: String)] = []
        for control in controls {
            guard let question = control.question, control.type != "hidden" else {
                pairs.append((control.name, control.name == "captcha" ? captcha ?? "" : control.value))
                continue
            }
            switch control.type {
            case "checkbox":
                if let position = control.position, answers.checked[question]?.contains(position) == true {
                    pairs.append((control.name, control.value))
                }
            case "radio":
                if let position = control.position, answers.choices[question] == position,
                   let options = questions.first(where: { $0.index == question })?.options {
                    pairs.append((control.name, options[position].value))
                }
            default:
                let text = (answers.texts[question] ?? "")
                    .replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r\n")
                pairs.append((control.name, text))
            }
        }
        return SSOForms.formBody(pairs)
    }

    static func parse(_ page: String, term: CourseEvaluationTerm, course: CourseEvaluationCourse) throws -> CourseEvaluationForm {
        let html = Markup.unixLines(page)
        var reader = CourseEvaluationFormReader(term: term)
        for event in Markup.events(html) { reader.read(event) }
        guard reader.inFormSeen else { throw CourseEvaluationPageChanged(problems: ["no answer form"]) }
        return try reader.form(course: course, html: html)
    }
}

nonisolated enum CourseEvaluationOutcome: Sendable, Equatable {
    case accepted
    /// Nothing was saved. `captcha` when the only complaint was the code.
    case rejected(captcha: Bool)
    case unknown

    static func judge(
        status: Int, location: String?, response: String, before: [String: Bool],
        after: CourseEvaluationList, courseNo: String
    ) -> CourseEvaluationOutcome {
        let afterDone = after.doneByCourse
        guard Set(afterDone.keys) == Set(before.keys) else { return .unknown }
        let flipped = afterDone.keys.filter { afterDone[$0] != before[$0] }
        let toList = status == 302 && location.flatMap { URL(string: $0, relativeTo: URL(string: CourseEvaluationTerm.origin)) }
            .map { ($0.scheme ?? "https") == "https" && ($0.host ?? "stuinfosys.ntust.edu.tw") == "stuinfosys.ntust.edu.tw"
                && $0.path == after.term.listPath } == true
        if toList && flipped == [courseNo] && afterDone[courseNo] == true { return .accepted }
        let errors = validationErrors(response)
        let rejectedOnForm = status == 200 && !errors.isEmpty
            && response.components(separatedBy: #"<form action="\#(after.term.submitPath)""#).count == 2
            && response.matches(of: #/name="courseNo" value="([^"]*)"/#).map { String($0.output.1) } == [courseNo]
        if flipped.isEmpty && ((toList && hasMessages(response)) || rejectedOnForm) {
            return .rejected(captcha: !errors.isEmpty && errors.allSatisfy(isCaptchaComplaint))
        }
        return .unknown
    }

    /// The lines of the validation summary a rejected post serves its form again with.
    static func validationErrors(_ page: String) -> [String] {
        let html = Markup.unixLines(page)
        guard let summary = html.firstMatch(of: #/<div class="validation-summary-errors[^"]*">(.*?)</div>/#.dotMatchesNewlines()) else {
            return []
        }
        return String(summary.output.1).matches(of: #/<li>(.*?)</li>/#.dotMatchesNewlines()).flatMap { item in
            String(item.output.1).split(separator: #/<br\s*/?>/#).map { Markup.text(String($0)) }
        }.filter { !$0.isEmpty }
    }

    private static func isCaptchaComplaint(_ line: String) -> Bool {
        line.contains("驗證碼") || line.localizedCaseInsensitiveContains("captcha")
    }

    private static func hasMessages(_ page: String) -> Bool {
        !validationErrors(page).isEmpty
            || page.contains("$.notify(")
            || page.firstMatch(of: #/\balert\(/#) != nil
            || page.firstMatch(of: #/class="[^"]*(?:alert-danger|alert-error|field-validation-error)/#) != nil
    }
}
