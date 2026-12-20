import Foundation

nonisolated enum CourseEvaluationTerm: String, CaseIterable, Sendable, Equatable {
    case midterm
    case final
}

nonisolated enum CourseEvaluationSection: Int, CaseIterable, Sendable, Identifiable {
    case general
    case lecture
    case project
    case internship

    var id: Int { rawValue }
}

nonisolated struct CourseEvaluationCourse: Identifiable, Hashable, Sendable {
    /// What the list's link posts to open the form.
    nonisolated struct Opening: Hashable, Sendable {
        let subKind: String
        let givelessonteach: String
    }

    let courseNo: String
    let name: String
    let teacher: String
    let section: CourseEvaluationSection
    let isDone: Bool
    /// Nil once the course is done, or once it is withdrawn: the list then offers no link.
    let opening: Opening?

    var id: String { courseNo }

    var isPending: Bool { !isDone && opening != nil }
    var isWithdrawn: Bool { !isDone && opening == nil }
}

nonisolated struct CourseEvaluationList: Sendable, Equatable {
    let term: CourseEvaluationTerm
    let courses: [CourseEvaluationCourse]
    /// The first table's anti-forgery token, the one the page's own `post()` sends.
    let token: String

    var doneByCourse: [String: Bool] {
        Dictionary(uniqueKeysWithValues: courses.map { ($0.courseNo, $0.isDone) })
    }
}

nonisolated struct CourseEvaluationAnswers: Sendable, Equatable {
    /// The option position picked, by question index.
    var choices: [Int: Int] = [:]
    var checked: [Int: Set<Int>] = [:]
    var texts: [Int: String] = [:]

    /// Whether `other` changes or drops an answer given here; blank text and no checked option
    /// are no answer.
    func isReplaced(by other: CourseEvaluationAnswers) -> Bool {
        choices.contains { other.choices[$0.key] != $0.value }
            || checked.contains { !$0.value.isEmpty && other.checked[$0.key] != $0.value }
            || texts.contains { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && other.texts[$0.key] != $0.value }
    }
}

nonisolated struct CourseEvaluationForm: Sendable, Equatable {
    nonisolated enum Kind: Sendable, Equatable {
        case single
        case multiple
        case text
    }

    nonisolated struct Option: Sendable, Equatable {
        let label: String
        let value: String
    }

    nonisolated struct Question: Sendable, Equatable, Identifiable {
        let index: Int
        let title: String
        /// The heading of the group the question is in, carried from the group's first question.
        let section: String
        let kind: Kind
        let options: [Option]
        /// A comment box, or the box a multiple choice's "other" reason goes in.
        let hasText: Bool
        let fields: [String: String]

        var id: Int { index }
    }

    nonisolated struct Control: Sendable, Equatable {
        let type: String
        let name: String
        var value: String
        let question: Int?
        let position: Int?
    }

    let term: CourseEvaluationTerm
    let courseNo: String
    let controls: [Control]
    let questions: [Question]
    let hasCaptcha: Bool
    /// Read in English, whose options post English values: it is posted in English too.
    let isEnglish: Bool
    /// What keeps one tap from filling the form; empty on a form of a term with layouts whose
    /// questions and scales the rules all list.
    let unknown: [String]
    /// The layout or notices the rules do not list, reported without keeping one tap from the form.
    let unseen: [String]
    /// What the backend is told about the form, for the rules to list it.
    var unlisted: [String] { unknown + unseen }
    let rules: CourseEvaluationRules.Form

    static func wireLength(_ text: String) -> Int {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .unicodeScalars.reduce(0) { $0 + ($1 == "\n" ? 2 : 1) }
    }

    func bestChoice(_ question: Question) -> Int? {
        guard question.kind == .single, let best = rules.best(of: question.options.map(\.label)) else { return nil }
        return question.options.firstIndex { $0.label == best }
    }

    func bestChecked(_ question: Question) -> Set<Int>? {
        guard question.kind == .multiple, let checked = rules.checked(of: question.options.map(\.label)) else { return nil }
        return Set(question.options.indices.filter { checked.contains(question.options[$0].label) })
    }

    /// The best option of each choice and `comment` in each comment box, on a form whose questions
    /// and scales are known; any other form, whose questions may read the other way round, keeps
    /// `answers` as they are.
    func bestAnswers(comment: String, keeping answers: CourseEvaluationAnswers = .init()) -> CourseEvaluationAnswers {
        guard hasBestAnswers else { return answers }
        var filled = answers
        for question in questions {
            switch question.kind {
            case .single: if let best = bestChoice(question) { filled.choices[question.index] = best }
            case .text: filled.texts[question.index] = comment
            case .multiple: if let checked = bestChecked(question) { filled.checked[question.index] = checked }
            }
        }
        return filled
    }

    var hasBestAnswers: Bool {
        unknown.isEmpty && questions.allSatisfy { $0.kind == .text || bestChoice($0) != nil || bestChecked($0) != nil }
    }

    func isComplete(_ answers: CourseEvaluationAnswers) -> Bool {
        questions.allSatisfy { question in
            let text = answers.texts[question.index] ?? ""
            guard Self.wireLength(text) <= rules.textLimit else { return false }
            switch question.kind {
            case .single:
                return answers.choices[question.index] != nil
            case .text:
                return true
            case .multiple:
                let checked = answers.checked[question.index] ?? []
                let namesOther = checked.contains { rules.otherLabels.contains(question.options[$0].label) }
                return !checked.isEmpty && (!namesOther || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}
