import Foundation
import Observation

@Observable
@MainActor
final class CourseEvaluations {
    enum Phase: Equatable {
        case idle
        case loading
        case open(CourseEvaluationList)
        case closed
        case failed
    }

    enum RowState: Equatable {
        case done
        case withdrawn
        case pending
        case needsHand
        case sending
    }

    struct BatchResult: Identifiable {
        let id = UUID()
        let sent: Int
    }

    private enum Source {
        case school(CourseEvaluationSite)
        case demo
    }

    static var entryURL: URL { CourseEvaluationSite.entryURL }

    private(set) var phase: Phase = .idle
    private(set) var needsHand: Set<String> = []
    private(set) var unsure: Set<String> = []
    var batchResult: BatchResult?
    let codeRequest = CourseEvaluationCodeRequest()
    let claims: CourseEvaluationClaims

    @ObservationIgnored private var source: Source?
    @ObservationIgnored private var studentId: String?
    @ObservationIgnored private var demoDone: Set<String> = []
    @ObservationIgnored let captchaReader: CourseEvaluationCaptchaClient

    init(
        captchaReader: CourseEvaluationCaptchaClient = CourseEvaluationCaptchaClient(),
        claims: CourseEvaluationClaims = .shared
    ) {
        self.captchaReader = captchaReader
        self.claims = claims
    }

    var site: CourseEvaluationSite? {
        if case .school(let site) = source { site } else { nil }
    }

    var isDemo: Bool {
        if case .demo = source { true } else { false }
    }

    var list: CourseEvaluationList? {
        if case .open(let list) = phase { list } else { nil }
    }

    var isBusy: Bool { !claims.courses.isEmpty }

    func courses(in section: CourseEvaluationSection) -> [CourseEvaluationCourse] {
        list?.courses.filter { $0.section == section } ?? []
    }

    func state(of course: CourseEvaluationCourse) -> RowState {
        if course.isDone { return .done }
        if course.isWithdrawn { return .withdrawn }
        if claims.courses.contains(course.courseNo) { return .sending }
        if needsHand.contains(course.courseNo) || unsure.contains(course.courseNo) { return .needsHand }
        return .pending
    }

    func fillable(in section: CourseEvaluationSection) -> [CourseEvaluationCourse] {
        guard let term = list?.term, CourseEvaluationRulesStore.current.rules.form.layouts[term.rawValue]?.isEmpty == false else { return [] }
        return courses(in: section).filter { state(of: $0) == .pending }
    }

    /// Nil credentials mean no stored sign-in, or a Keychain the device has not unlocked yet.
    /// False when the read failed, so the page can show it while it keeps the list it has.
    @discardableResult
    func load(studentId: String?, password: String?, signIn: SignIn, session: URLSession = NTUSTSessionManager.shared.session) async -> Bool {
        guard let studentId, let password else {
            reset(for: nil)
            return true
        }
        reset(for: studentId)
        if let site, !site.signIn.isCurrent { codeRequest.reply(nil) }
        if signIn.isDemo {
            source = .demo
            phase = .open(CourseEvaluationDemo.list(done: demoDone))
            return true
        }
        let site = CourseEvaluationSite(
            session: session, studentId: studentId, password: password, signIn: signIn
        )
        source = .school(site)
        if list == nil, phase != .closed { phase = .loading }
        do {
            let opened = try await TransientRetry.run { try await CourseEvaluationReminder.openList(on: site) }
            guard signIn.isCurrent, self.studentId == studentId else { return true }
            if let opened { apply(opened) } else { phase = .closed }
            return true
        } catch {
            guard signIn.isCurrent, self.studentId == studentId else { return true }
            if list == nil { phase = .failed }
            return false
        }
    }

    func apply(_ list: CourseEvaluationList) {
        if let signIn = site?.signIn { CourseEvaluationUnsure.settle(with: list, for: signIn) }
        unsure = CourseEvaluationUnsure.courses()
        needsHand.subtract(list.courses.filter(\.isDone).map(\.courseNo))
        phase = .open(list)
    }

    func markNeedsHand(_ courseNo: String) {
        needsHand.insert(courseNo)
        unsure = CourseEvaluationUnsure.courses()
    }

    func markDoneInDemo(_ courseNo: String) {
        demoDone.insert(courseNo)
        phase = .open(CourseEvaluationDemo.list(done: demoDone))
    }

    /// Sends every pending course of the section with the best answers, one after another, each
    /// confirmed on the list before the next. A course whose form this app does not know, or whose
    /// post is not confirmed, is left for the student.
    func fillAll(_ section: CourseEvaluationSection) async {
        let targets = fillable(in: section)
        guard !targets.isEmpty, !isBusy, let term = list?.term else { return }
        let claimed = claims.claim(targets.map(\.courseNo))
        defer { claims.release(claimed) }
        guard let site else {
            await fillAllInDemo(targets)
            return
        }
        var sent = 0
        var leftOver: Set<String> = []
        var stopped = false
        defer {
            if owns(site) {
                needsHand.formUnion(leftOver)
                unsure = CourseEvaluationUnsure.courses()
                if !leftOver.isEmpty, !stopped { batchResult = BatchResult(sent: sent) }
            }
        }
        guard var current = try? await CourseEvaluationReminder.list(term, on: site), owns(site) else {
            leftOver = claimed
            return
        }
        apply(current)
        // `unsure` is read again by `apply`: another list may have posted since this one showed.
        let pending = targets.filter { isPending($0.courseNo, in: current) && !unsure.contains($0.courseNo) }
        let forms = await site.forms(for: pending, in: current)
        guard owns(site) else { return }
        let ready = pending.filter { forms[$0.courseNo]?.hasBestAnswers == true }
        leftOver = Set(pending.map(\.courseNo)).subtracting(ready.map(\.courseNo))
        claims.release(claimed.subtracting(ready.map(\.courseNo)))
        guard !ready.isEmpty else { return }
        var code: String?
        if ready.contains(where: { forms[$0.courseNo]?.hasCaptcha == true }) {
            switch await captcha(site: site) {
            case .code(let read): code = read
            case .cancelled:
                stopped = true
                return
            case .unavailable:
                leftOver.formUnion(ready.map(\.courseNo))
                return
            }
        }
        // Typing a code can take long enough for a course to be done in a browser meanwhile.
        guard let read = try? await CourseEvaluationReminder.list(term, on: site), owns(site) else {
            leftOver.formUnion(ready.map(\.courseNo))
            return
        }
        current = read
        apply(read)
        var captchaRetries = 0
        var queue = ready[...]
        while let course = queue.first, let form = forms[course.courseNo] {
            guard owns(site), let body = form.body(form.bestAnswers(comment: ""), captcha: code) else {
                leftOver.formUnion(queue.map(\.courseNo))
                return
            }
            // Done elsewhere since the batch began, such as in a browser.
            guard isPending(course.courseNo, in: current), !unsure.contains(course.courseNo) else {
                claims.release([course.courseNo])
                queue = queue.dropFirst()
                continue
            }
            let (outcome, after) = await CourseEvaluationReminder.submit(body, of: form, before: current, on: site)
            guard owns(site) else { return }
            if let after {
                current = after
                apply(after)
            }
            switch outcome {
            case .accepted:
                sent += 1
                claims.release([course.courseNo])
                queue = queue.dropFirst()
            case .rejected(captcha: true):
                captchaRetries += 1
                guard captchaRetries <= 2, case .code(let next) = await captcha(site: site),
                      let read = try? await CourseEvaluationReminder.list(term, on: site), owns(site) else {
                    leftOver.formUnion(queue.map(\.courseNo))
                    return
                }
                code = next
                current = read
                apply(read)
            case .rejected:
                leftOver.insert(course.courseNo)
                claims.release([course.courseNo])
                queue = queue.dropFirst()
            case .unknown:
                leftOver.formUnion(queue.map(\.courseNo))
                return
            }
        }
    }

    private func fillAllInDemo(_ targets: [CourseEvaluationCourse]) async {
        let studentId = self.studentId
        try? await AppClock.sleep(until: .now + .seconds(1))
        guard isDemo, self.studentId == studentId else { return }
        demoDone.formUnion(targets.map(\.courseNo))
        phase = .open(CourseEvaluationDemo.list(done: demoDone))
    }

    /// False while any post is under way, from this list or another.
    func hold(_ courseNo: String) -> Bool {
        guard !isBusy else { return false }
        return !claims.claim([courseNo]).isEmpty
    }

    func release(_ courseNo: String) { claims.release([courseNo]) }

    func owns(_ site: CourseEvaluationSite) -> Bool {
        site.signIn.isCurrent && studentId == site.studentId
    }

    private func isPending(_ courseNo: String, in list: CourseEvaluationList) -> Bool {
        list.courses.contains { $0.courseNo == courseNo && $0.isPending }
    }

    private func captcha(site: CourseEvaluationSite) async -> CourseEvaluationCaptchaSolver.Answer {
        await CourseEvaluationCaptchaSolver(site: site, reader: captchaReader).code(asking: codeRequest) { owns(site) }
    }

    func newPromptImage() async {
        guard let site, let prompt = codeRequest.beginNewImage() else { return }
        codeRequest.endNewImage(try? await site.captcha(), for: prompt)
    }

    private func reset(for studentId: String?) {
        guard studentId != self.studentId else { return }
        self.studentId = studentId
        phase = .idle
        needsHand = []
        unsure = []
        demoDone = []
        source = nil
        codeRequest.reply(nil)
    }
}
