import Foundation
import Observation

@Observable
@MainActor
final class CourseEvaluationDraft {
    enum Phase: Equatable {
        case loading
        case ready(CourseEvaluationForm)
        case failed
    }

    let course: CourseEvaluationCourse
    private(set) var phase: Phase = .loading
    var answers = CourseEvaluationAnswers()
    private(set) var isSending = false
    /// Shown once the backend could not read the captcha: the student types it.
    private(set) var captchaImage: Data?
    var captchaCode = ""
    /// Why nothing was sent, while no captcha image came. The answers stay for another Send.
    var sendFailure: LocalizedStringResource?
    /// Reading a new image replaces the code at the school, so nothing is sent meanwhile.
    private(set) var isRenewingCaptcha = false

    @ObservationIgnored private let owner: CourseEvaluations
    /// The account the form was opened for; a post goes only to it.
    @ObservationIgnored private var site: CourseEvaluationSite?

    init(course: CourseEvaluationCourse, in owner: CourseEvaluations) {
        self.course = course
        self.owner = owner
    }

    var form: CourseEvaluationForm? {
        if case .ready(let form) = phase { form } else { nil }
    }

    var canSend: Bool {
        guard let form, !isSending, !isRenewingCaptcha, form.isComplete(answers) else { return false }
        return captchaImage == nil || captchaCode.count == 4
    }

    func load() async {
        guard form == nil else { return }
        phase = .loading
        guard let site = owner.site else {
            phase = owner.isDemo ? .ready(CourseEvaluationDemo.form(for: course)) : .failed
            return
        }
        self.site = site
        guard let current = owner.list, let form = try? await site.form(for: course, in: current), owner.owns(site) else {
            phase = .failed
            return
        }
        phase = .ready(form)
    }

    var canFillBest: Bool { form?.hasBestAnswers == true }

    var fillBestReplacesAnswers: Bool {
        guard let best = bestAnswers else { return false }
        return answers.isReplaced(by: best)
    }

    func fillBest() {
        guard let best = bestAnswers else { return }
        answers = best
    }

    private var bestAnswers: CourseEvaluationAnswers? {
        guard let form else { return nil }
        return form.bestAnswers(comment: form.isEnglish ? "None" : "無", keeping: answers)
    }

    /// Sends the answers once. True when the course is done or left for the student, and the page
    /// can close; false while a typed code is still needed or no captcha came.
    func send() async -> Bool {
        guard let form, canSend, owner.hold(course.courseNo) else { return false }
        let typedCode = captchaCode
        isSending = true
        defer {
            isSending = false
            owner.release(course.courseNo)
        }
        guard let site else {
            if owner.isDemo { owner.markDoneInDemo(course.courseNo) }
            return true
        }
        guard owner.owns(site) else { return true }
        let read = try? await CourseEvaluationReminder.list(form.term, on: site)
        guard owner.owns(site) else { return true }
        guard let before = read else {
            owner.markNeedsHand(course.courseNo)
            return true
        }
        owner.apply(before)
        let stillPending = before.courses.contains { $0.courseNo == course.courseNo && $0.isPending }
        guard stillPending else { return true }
        var code: String?
        if form.hasCaptcha {
            if captchaImage != nil {
                code = typedCode
            } else {
                let solved: CourseEvaluationCaptchaSolver.Solved
                do {
                    solved = try await CourseEvaluationCaptchaSolver(site: site, reader: owner.captchaReader).solve()
                } catch {
                    guard owner.owns(site) else { return true }
                    sendFailure = TransientRetry.isOffline(error) ? "error_network_unavailable" : "course_evaluation_load_failed"
                    return false
                }
                guard owner.owns(site) else { return true }
                switch solved {
                case .code(let read): code = read
                case .typed(let image):
                    captchaImage = image
                    return false
                }
            }
        }
        guard owner.owns(site), let body = form.body(answers, captcha: code) else { return false }
        let (outcome, after) = await CourseEvaluationReminder.submit(body, of: form, before: before, on: site)
        guard owner.owns(site) else { return true }
        if let after { owner.apply(after) }
        switch outcome {
        case .accepted:
            return true
        case .rejected(captcha: true):
            captchaImage = await renewedCaptcha { try? await site.captcha() }
            if captchaImage == nil, owner.owns(site) { owner.markNeedsHand(course.courseNo) }
            return captchaImage == nil
        case .rejected, .unknown:
            owner.markNeedsHand(course.courseNo)
            return true
        }
    }

    func newCaptchaImage() async {
        guard let site, !isSending, !isRenewingCaptcha, owner.owns(site) else { return }
        guard let image = await renewedCaptcha({ try? await site.captcha() }), owner.owns(site) else { return }
        captchaImage = image
    }

    func renewedCaptcha(_ read: () async -> Data?) async -> Data? {
        isRenewingCaptcha = true
        captchaCode = ""
        defer {
            isRenewingCaptcha = false
            captchaCode = ""
        }
        return await read()
    }
}

/// Reads the session's captcha through the backend, fetching a new one while the reader is not
/// sure, at most three times; past that, or when the backend reads nothing, the student types it.
struct CourseEvaluationCaptchaSolver {
    enum Solved: Equatable {
        case code(String)
        case typed(Data)
    }

    let site: CourseEvaluationSite
    let reader: CourseEvaluationCaptchaClient

    /// Throws when not even the first image came.
    func solve() async throws -> Solved {
        var image = try await site.captcha()
        for attempt in 1...3 {
            do {
                if let code = try await reader.read(image, for: site.signIn) { return .code(code) }
            } catch {
                return .typed(image)
            }
            guard attempt < 3, let next = try? await site.captcha() else { break }
            image = next
        }
        return .typed(image)
    }

    enum Answer {
        case code(String)
        case cancelled
        case unavailable
    }

    /// For one tap: a code the student types goes through `request`, asked only while `owner` still
    /// holds once the backend has answered.
    func code(asking request: CourseEvaluationCodeRequest, while owner: () -> Bool) async -> Answer {
        let solved = try? await solve()
        guard owner() else { return .cancelled }
        switch solved {
        case .code(let code)?: return .code(code)
        case .typed(let image)?: return await request.ask(showing: image).map(Answer.code) ?? .cancelled
        case nil: return .unavailable
        }
    }
}
