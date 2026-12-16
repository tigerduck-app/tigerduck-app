import Foundation

nonisolated enum CourseEvaluationTerm: Sendable, Equatable {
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
    /// A final-term layout, language and notices whose best answers were checked on the live site,
    /// the only forms one tap fills.
    let isKnown: Bool

    /// The school's limit for a text answer, counted as posted: a newline goes out as two characters.
    static let textLimit = 300
    static let otherLabels: Set<String> = ["其他", "Other reason"]

    /// The best option of every option set seen on a final form.
    static let bestOptions: [[String]: String] = [
        ["優", "良", "可", "不佳", "差"]: "優",
        ["優", "良", "尚可", "不佳", "差"]: "優",
        ["優", "佳", "可", "不佳", "差"]: "優",
        ["優", "佳", "可", "差", "劣"]: "優",
        ["非常同意", "同意", "普通", "不同意", "非常不同意"]: "非常同意",
        ["會", "不會", "沒意見"]: "會",
        ["從不缺課", "缺課1-2次", "缺課3-4次", "缺課5-9次", "缺課10次 (含) 以上"]: "從不缺課",
        // The fourth option has an en dash where the others have a hyphen.
        ["0小時", "1小時以內 (包含1小時)", "超過1- 2小時以下", "超過2 – 3小時以下", "超過3 - 4小時以下", "超過4小時"]: "超過4小時",
    ]

    static func wireLength(_ text: String) -> Int {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .unicodeScalars.reduce(0) { $0 + ($1 == "\n" ? 2 : 1) }
    }

    func bestChoice(_ question: Question) -> Int? {
        guard question.kind == .single, let best = Self.bestOptions[question.options.map(\.value)] else { return nil }
        return question.options.firstIndex { $0.value == best }
    }

    /// The best option of each single choice and `comment` in each comment box, on a form whose
    /// layout and scales are known; any other form, whose questions may read the other way round,
    /// keeps `answers` as they are.
    func bestAnswers(comment: String, keeping answers: CourseEvaluationAnswers = .init()) -> CourseEvaluationAnswers {
        guard hasBestAnswers else { return answers }
        var filled = answers
        for question in questions {
            switch question.kind {
            case .single: if let best = bestChoice(question) { filled.choices[question.index] = best }
            case .text: filled.texts[question.index] = comment
            case .multiple: break
            }
        }
        return filled
    }

    /// Every single choice has a best answer and nothing else needs one.
    var hasBestAnswers: Bool {
        isKnown && questions.allSatisfy { $0.kind == .text || bestChoice($0) != nil }
    }

    func isComplete(_ answers: CourseEvaluationAnswers) -> Bool {
        questions.allSatisfy { question in
            let text = answers.texts[question.index] ?? ""
            guard Self.wireLength(text) <= Self.textLimit else { return false }
            switch question.kind {
            case .single:
                return answers.choices[question.index] != nil
            case .text:
                return true
            case .multiple:
                let checked = answers.checked[question.index] ?? []
                let namesOther = checked.contains { Self.otherLabels.contains(question.options[$0].label) }
                return !checked.isEmpty && (!namesOther || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}
