import Foundation

/// Courses the demo account sends are marked done on the device only; nothing reaches the school.
enum CourseEvaluationDemo {
    static func list(done: Set<String>, fixture: DemoFixture? = .bundled) -> CourseEvaluationList {
        let courses = fixture?.courseEvaluations?.courses ?? []
        let rows = courses.enumerated().map { index, course in
            let isDone = course.done == true || done.contains(course.courseNo)
            return CourseEvaluationCourse(
                courseNo: course.courseNo, name: course.name.text(in: .shown), teacher: course.teacher.text(in: .shown),
                section: .general, isDone: isDone,
                opening: isDone || course.withdrawn == true ? nil : .init(subKind: "0", givelessonteach: "T00\(index)")
            )
        }
        return CourseEvaluationList(term: .final, courses: rows, token: "demo")
    }

    static func form(
        for course: CourseEvaluationCourse, fixture: DemoFixture? = .bundled, language: DemoLanguage = .shown
    ) -> CourseEvaluationForm {
        let questions = (fixture?.courseEvaluations?.questions ?? []).enumerated().map { index, question in
            let options = (question.options ?? []).map { $0.text(in: language) }
            return CourseEvaluationForm.Question(
                index: index, title: question.title.text(in: language), section: question.section.text(in: language),
                kind: options.isEmpty ? .text : .single,
                options: options.map { CourseEvaluationForm.Option(label: $0, value: $0) }, hasText: options.isEmpty,
                fields: [:]
            )
        }
        return CourseEvaluationForm(
            term: .final, courseNo: course.courseNo, controls: [], questions: questions, hasCaptcha: false,
            isEnglish: language == .en, unknown: [],
            unseen: [], rules: CourseEvaluationRules.builtIn.form
        )
    }
}
