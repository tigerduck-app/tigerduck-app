import Foundation
import Observation

@Observable
@MainActor
final class CourseEvaluationCodeRequest {
    struct Prompt: Identifiable {
        let id = UUID()
        var image: Data
    }

    var prompt: Prompt?
    @ObservationIgnored private var answer: CheckedContinuation<String?, Never>?
    /// While no page shows the prompt, a batch asking would wait on a sheet nobody sees and hold its
    /// courses' claims for good.
    @ObservationIgnored private var isShown = false

    /// The typed code, or nil when the student cancels, a newer request replaces this one, or no
    /// page shows it.
    func ask(showing image: Data) async -> String? {
        guard isShown else { return nil }
        return await withCheckedContinuation { continuation in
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

    func show() {
        isShown = true
    }

    func hide() {
        isShown = false
        reply(nil)
    }
}
