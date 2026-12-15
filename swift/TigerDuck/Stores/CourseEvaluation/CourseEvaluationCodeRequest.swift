import Foundation
import Observation

/// The captcha shown for the student to type while one tap waits on the code.
@Observable
@MainActor
final class CourseEvaluationCodeRequest {
    struct Prompt: Identifiable {
        let id = UUID()
        var image: Data
    }

    var prompt: Prompt?
    @ObservationIgnored private var answer: CheckedContinuation<String?, Never>?

    /// The typed code, or nil when the student cancels or a newer request replaces this one.
    func ask(showing image: Data) async -> String? {
        await withCheckedContinuation { continuation in
            answer?.resume(returning: nil)
            answer = continuation
            prompt = Prompt(image: image)
        }
    }

    func reply(_ code: String?) {
        prompt = nil
        answer?.resume(returning: code)
        answer = nil
    }
}
