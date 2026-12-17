import Foundation

/// What the school's evaluation pages held when this app's answers were checked against them, as
/// the backend serves it (`GET /v4/course-evaluations/rules`,
/// https://github.com/tigerduck-app/tigerduck-backend/blob/main/docs/api-v4.md). A page with
/// anything else is not posted, and one tap fills only a term with layouts and only questions and
/// scales listed.
nonisolated struct CourseEvaluationRules: Codable, Equatable, Sendable {
    nonisolated struct List: Codable, Equatable, Sendable {
        /// The list's headings in page order, in each language the school serves the page in.
        let headings: [[String]]
        let headers: [[String]]
        /// The note of a course withdrawn in the second drop period, which the list keeps unchecked
        /// and without a link.
        let withdrawnNotes: [String]

        private enum CodingKeys: String, CodingKey {
            case headings, headers
            case withdrawnNotes = "withdrawn_notes"
        }
    }

    nonisolated struct BestOption: Codable, Equatable, Sendable {
        let options: [String]
        let best: String
    }

    nonisolated struct BestChecks: Codable, Equatable, Sendable {
        let options: [String]
        let checked: [String]
    }

    nonisolated struct Form: Codable, Equatable, Sendable {
        let scripts: [String]
        let inlineScripts: [String]
        /// Attributes that check, prefill or reroute what a browser posts; any `on` handler counts too.
        let checkAttributes: [String]
        let formKeys: [String]
        let hiddenKeys: [String]
        /// Each term's layouts, by `CourseEvaluationTerm` raw value, as question type and
        /// `TitleNo.QuestionNo`; one tap fills no form of a term without any.
        let layouts: [String: [String]]
        /// The notices of a form, in each language, as the page states them.
        let notices: [String]
        /// Each question by its title, in each language, with the options it shows: one tap
        /// fills a form only when every question reads as checked, so a reworded question or a moved
        /// scale is answered by hand.
        let questions: [String: [String]]
        /// The best option of each single choice's option set.
        let bestOptions: [BestOption]
        /// The options to check of each multiple choice's option set.
        let bestChecks: [BestChecks]
        let otherLabels: [String]
        /// The school's limit for a text answer, counted as posted: a newline goes out as two characters.
        let textLimit: Int

        private enum CodingKeys: String, CodingKey {
            case scripts
            case inlineScripts = "inline_scripts"
            case checkAttributes = "check_attributes"
            case formKeys = "form_keys"
            case hiddenKeys = "hidden_keys"
            case layouts, notices, questions
            case bestOptions = "best_options"
            case bestChecks = "best_checks"
            case otherLabels = "other_labels"
            case textLimit = "text_limit"
        }

        func best(of options: [String]) -> String? {
            bestOptions.first { $0.options == options }?.best
        }

        func checked(of options: [String]) -> [String]? {
            bestChecks.first { $0.options == options }?.checked
        }

        /// What keeps one tap from filling a form of `term` with these questions and controls: a term
        /// without layouts, a question or scale the rules do not list, or an answer under another name.
        func unknown(
            in questions: [CourseEvaluationForm.Question], controls: [CourseEvaluationForm.Control], term: CourseEvaluationTerm
        ) -> [String] {
            var unknown: [String] = []
            if (layouts[term.rawValue] ?? []).isEmpty { unknown.append("no layouts \(term.rawValue)") }
            for question in questions where self.questions[question.title] != question.options.map(\.label) {
                unknown.append("question \(question.title) \(question.options.map(\.label))")
            }
            for question in questions {
                let values = question.options.map(\.label)
                let known = switch question.kind {
                case .single: best(of: values) != nil
                case .multiple: checked(of: values) != nil
                case .text: true
                }
                if !known { unknown.append("no best option in \(values)") }
            }
            // A checkbox posts under its own option's name, beside a hidden twin of that name.
            if !controls.allSatisfy({ control in
                guard control.type != "hidden", let question = control.question else { return true }
                guard control.type == "checkbox" else { return control.name == "qs[\(question)].Value" }
                return control.name.hasPrefix("qs[\(question)].")
                    && control.name.wholeMatch(of: #/qs\[\d+\]\.Options\[\d+\]\.OIsChecked/#) != nil
            }) {
                unknown.append("answer names")
            }
            return unknown
        }

        /// A layout or notice the rules do not list: neither changes an answer, so it is only reported.
        func unseen(in questions: [CourseEvaluationForm.Question], notices: Set<String>, term: CourseEvaluationTerm) -> [String] {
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
            var unseen: [String] = []
            if !(layouts[term.rawValue] ?? []).contains(layout) { unseen.append("layout \(term.rawValue) \(layout)") }
            if notices.isEmpty { unseen.append("no notice") }
            return unseen + notices.filter { !self.notices.contains($0) }.sorted().map { "notice \($0)" }
        }
    }

    static let schema = 1

    let schema: Int
    let list: List
    let form: Form

    /// Whether the readers can go by these rules, as the backend's model checks them: the schema
    /// they were written for, the four sections and nine columns they read, one best option offered
    /// by each set. A form is refused for at least every attribute the built-in rules refuse it for,
    /// and a set the built-in rules know, in any order, keeps its best option.
    var isUsable: Bool {
        let texts = list.withdrawnNotes + form.scripts + form.inlineScripts + form.checkAttributes + form.formKeys
            + form.hiddenKeys + form.layouts.values.joined() + form.notices + form.otherLabels
        return schema == Self.schema && !texts.contains("")
            && !list.headings.isEmpty && list.headings.allSatisfy { $0.count == 4 && !$0.contains("") }
            && !list.headers.isEmpty && list.headers.allSatisfy { $0.count == 9 }
            && Set(Self.builtIn.form.checkAttributes).isSubset(of: form.checkAttributes)
            && !form.formKeys.isEmpty && !form.hiddenKeys.isEmpty
            && form.bestOptions.allSatisfy { $0.options.count >= 2 && $0.options.contains($0.best) }
            && Set(form.bestOptions.map(\.options)).count == form.bestOptions.count
            && Set(form.layouts.keys).isSubset(of: CourseEvaluationTerm.allCases.map(\.rawValue))
            && form.bestChecks.allSatisfy {
                !$0.checked.isEmpty && Set($0.checked).isSubset(of: $0.options) && Set($0.checked).isDisjoint(with: form.otherLabels)
            }
            && Set(form.bestChecks.map(\.options)).count == form.bestChecks.count
            && form.bestOptions.allSatisfy { option in
                Self.builtIn.form.bestOptions.first { Set($0.options) == Set(option.options) }.map { $0.best == option.best } ?? true
            }
            && (1...10_000).contains(form.textLimit)
    }

    static let builtIn = CourseEvaluationBuiltInRules.rules
}
