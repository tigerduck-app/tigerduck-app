import Foundation

/// The demo account's course evaluations: made-up courses, a form of the common layout, and courses
/// marked done on the device only. Nothing reaches the school.
enum CourseEvaluationDemo {
    private static let courses: [(String, String, String)] = [
        ("CS2008302", "計算機組織與結構", "林建宏"),
        ("CS3014301", "Python 程式設計與資料分析", "張雅婷"),
        ("GE3601301", "科技與社會", "陳思妤"),
    ]

    static func list(done: Set<String>) -> CourseEvaluationList {
        let rows = courses.enumerated().map { index, course in
            let isDone = index == courses.count - 1 || done.contains(course.0)
            return CourseEvaluationCourse(
                courseNo: course.0, name: course.1, teacher: course.2, section: .general, isDone: isDone,
                opening: isDone ? nil : .init(subKind: "0", givelessonteach: "T00\(index)")
            )
        }
        return CourseEvaluationList(term: .final, courses: rows, token: "demo")
    }

    static func form(for course: CourseEvaluationCourse) -> CourseEvaluationForm {
        let ratings = ["優", "良", "可", "不佳", "差"].map { CourseEvaluationForm.Option(label: $0, value: $0) }
        let titles = ["1. 教師授課準備充分。", "2. 教師授課內容充實。", "3. 教師能清楚說明課程內容。", "4. 整體而言，我對這門課感到滿意。"]
        var questions = titles.enumerated().map { index, title in
            CourseEvaluationForm.Question(
                index: index, title: title, section: "一、課程與教學", kind: .single, options: ratings, hasText: false, fields: [:]
            )
        }
        questions.append(.init(
            index: titles.count, title: "請寫下您對這門課的建議。", section: "二、建議", kind: .text,
            options: [], hasText: true, fields: [:]
        ))
        return CourseEvaluationForm(
            term: .final, courseNo: course.courseNo, controls: [], questions: questions, hasCaptcha: false, isKnown: true
        )
    }
}
