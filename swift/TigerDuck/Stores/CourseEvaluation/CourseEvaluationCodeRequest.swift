import Foundation
import Observation

@Observable
@MainActor
final class CourseEvaluationCodeRequest {
    struct Prompt: Identifiable {
        let id = UUID()
        var image: Data
        /// Reading a new image replaces the code at the school, so no code is taken meanwhile.
        var isRenewing = false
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
        if code != nil, prompt?.isRenewing == true { return }
        prompt = nil
        answer?.resume(returning: code)
        answer = nil
    }

    /// The prompt a new image is read for; nil while none is shown or one is read already.
    func beginNewImage() -> Prompt.ID? {
        guard prompt?.isRenewing == false else { return nil }
        prompt?.isRenewing = true
        return prompt?.id
    }

    /// Ends that read; `image`, when it came, replaces the one shown, unless another prompt took its place.
    func endNewImage(_ image: Data?, for id: Prompt.ID) {
        guard prompt?.id == id else { return }
        if let image { prompt?.image = image }
        prompt?.isRenewing = false
    }

    func show() {
        isShown = true
    }

    func hide() {
        isShown = false
        reply(nil)
    }
}
