import Foundation

/// Reads the answer form as the school's page lays it out: a question is its six hidden fields, then
/// its controls, with the heading above them as its title.
nonisolated struct CourseEvaluationFormReader {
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
    let rules: CourseEvaluationRules.Form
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


    init(term: CourseEvaluationTerm, rules: CourseEvaluationRules.Form) {
        self.term = term
        self.rules = rules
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
        var found = Set(a.keys.filter { rules.checkAttributes.contains($0) || $0.hasPrefix("data-val") || $0.hasPrefix("on") })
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

    func form(course: CourseEvaluationCourse, html: String, english: Bool) throws -> CourseEvaluationForm {
        var problems = checks
        problems += scripts.filter { !rules.scripts.contains($0) }.map { "script \($0.prefix { $0 != "?" && $0 != "#" })" }
        problems += inline.filter { !rules.inlineScripts.contains($0) }.map { "inline script of \($0.count) characters" }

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

        let allowed = Set(rules.formKeys).union(term == .final ? ["captcha"] : [])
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

        let params = Dictionary(controls.filter { rules.formKeys.contains($0.name) }.map { ($0.name, $0.value) }) { first, _ in first }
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
            if Set(draft.fields.keys) != Set(rules.hiddenKeys) { problems.append("qs[\(index)] hidden fields") }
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
        // An added block's questions, numbered by a letter (X, Z), carry that letter twice as CourseNo.
        if questions.contains(where: { question in
            let block = (question.fields["TitleNo"] ?? "").first.flatMap { $0.isLetter ? $0 : nil }
            return question.fields["CourseNo"] != block.map { String(repeating: $0, count: 2) } ?? prefix
        }) {
            problems.append("CourseNo values")
        }
        // A radio posts the text it shows, in the page's language; a checkbox posts "true".
        if questions.contains(where: { question in
            question.options.contains { question.kind == .multiple ? $0.value != "true" : $0.label != $0.value }
        }) {
            problems.append("an option shows text other than the value it posts")
        }
        // The menu's one language link goes to the language the page is not in.
        let languageLinks = Markup.withoutComments(html).matches(of: #/href="/JudgeCourseServ/\?ntustLan=([A-Za-z-]+)/#).map { String($0.output.1) }
        if languageLinks != [english ? "zh-TW" : "en-US"] {
            problems.append(english ? "not served in English" : "not served in Chinese")
        }
        if questions.isEmpty { problems.append("no questions") }
        guard problems.isEmpty else { throw CourseEvaluationPageChanged(problems: problems) }

        let notices = Set(html.matches(of: #/<h4 class="alert-heading">(.*?)</h4>\s*<p class="mb-1">(.*?)</p>/#.dotMatchesNewlines())
            .map { Markup.text(String($0.output.1) + " " + String($0.output.2)) })

        return CourseEvaluationForm(
            term: term, courseNo: course.courseNo, controls: built, questions: questions,
            hasCaptcha: !captchas.isEmpty, isEnglish: english,
            unknown: rules.unknown(in: questions, controls: built, term: term),
            unseen: rules.unseen(in: questions, notices: notices, term: term), rules: rules
        )
    }
}
