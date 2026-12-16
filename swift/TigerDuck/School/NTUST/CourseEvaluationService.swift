import Defaults
import Foundation

nonisolated enum CourseEvaluationError: Error, Equatable {
    case notAuthenticated
    case invalidResponse
    case pageChanged
    case serverError
}

struct CourseEvaluationSite {
    static let entryURL = URL.knownGood("https://stuinfosys.ntust.edu.tw/JudgeCourseServ/")
    private static let host = "stuinfosys.ntust.edu.tw"

    let session: URLSession
    let studentId: String
    let password: String
    let signIn: SignIn

    /// The open evaluation's list, or nil while none is open.
    func openList() async throws -> CourseEvaluationList? {
        guard signIn.isCurrent else { throw CourseEvaluationError.notAuthenticated }
        if !(await NTUSTSessionManager.shared.probeCookiesValid(using: session, for: signIn)) {
            guard signIn.isCurrent else { throw CourseEvaluationError.notAuthenticated }
            try await signInToService()
        }
        let (html, http) = try await signedInPage(URLRequest(url: Self.entryURL))
        // A server error at the entry page says nothing about whether an evaluation is open.
        guard http.statusCode < 500 else { throw CourseEvaluationError.serverError }
        guard let path = http.url?.path, let term = CourseEvaluationTerm(listPath: path) else { return nil }
        return try await parsed { try CourseEvaluationList.parse(html, term: term) }
    }

    func list(_ term: CourseEvaluationTerm) async throws -> CourseEvaluationList {
        let (html, _) = try await signedInPage(URLRequest(url: Self.url(term.listPath)))
        return try await parsed { try CourseEvaluationList.parse(html, term: term) }
    }

    /// Opens a course's form as the list's own link does. Opening one records nothing.
    func form(for course: CourseEvaluationCourse, in list: CourseEvaluationList) async throws -> CourseEvaluationForm {
        guard let opening = course.opening else { throw CourseEvaluationError.invalidResponse }
        var request = URLRequest(url: Self.url(list.term.formPath))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue(CourseEvaluationTerm.origin, forHTTPHeaderField: "Origin")
        request.setValue(CourseEvaluationTerm.origin + list.term.listPath, forHTTPHeaderField: "Referer")
        request.httpBody = Data(SSOForms.formBody([
            ("courseNo", course.courseNo), ("subKind", opening.subKind),
            ("givelessonteach", opening.givelessonteach), ("__RequestVerificationToken", list.token),
        ]).utf8)
        let (html, http) = try await signedInPage(request)
        guard http.url?.path == list.term.formPath else { throw CourseEvaluationError.pageChanged }
        return try await parsed { try CourseEvaluationForm.parse(html, term: list.term, course: course) }
    }

    /// The forms that opened, by course number, a few at a time: the school once took a burst from
    /// one address for an attack.
    func forms(for courses: [CourseEvaluationCourse], in list: CourseEvaluationList) async -> [String: CourseEvaluationForm] {
        var forms: [String: CourseEvaluationForm] = [:]
        for start in stride(from: 0, to: courses.count, by: 4) {
            await withTaskGroup(of: (String, CourseEvaluationForm?).self) { group in
                for course in courses[start..<min(start + 4, courses.count)] {
                    group.addTask { (course.courseNo, try? await form(for: course, in: list)) }
                }
                for await (courseNo, form) in group {
                    if let form { forms[courseNo] = form }
                }
            }
        }
        return forms
    }

    /// A new captcha, which replaces the session's earlier one.
    func captcha() async throws -> Data {
        let stamp = Int(Date().timeIntervalSince1970 * 1000)
        let url = Self.url("/JudgeCourseServ/Captcha/GenerateCaptcha?t=\(stamp)")
        guard signIn.isCurrent else { throw CourseEvaluationError.notAuthenticated }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200, response.mimeType == "image/png", data.count <= 64 * 1024,
              data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) else {
            throw CourseEvaluationError.invalidResponse
        }
        return data
    }

    /// Posts one course's answers once and judges the outcome on the list read after it. A course
    /// stays marked unsure until an outcome is known, and is never posted again automatically.
    func submit(
        _ body: String, of form: CourseEvaluationForm, before: CourseEvaluationList
    ) async -> (outcome: CourseEvaluationOutcome, list: CourseEvaluationList?, listReadStartedAt: Date) {
        guard signIn.isCurrent else { return (.unknown, nil, Date()) }
        CourseEvaluationUnsure.mark(form.courseNo, for: signIn)
        var request = URLRequest(url: Self.url(form.term.submitPath))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue(CourseEvaluationTerm.origin, forHTTPHeaderField: "Origin")
        request.setValue(CourseEvaluationTerm.origin + form.term.formPath, forHTTPHeaderField: "Referer")
        request.httpBody = Data(body.utf8)
        guard let (data, response) = try? await session.data(for: request, delegate: NoRedirectSessionDelegate()),
              let http = response as? HTTPURLResponse else { return (.unknown, nil, Date()) }
        let afterStartedAt = Date()
        guard let after = try? await list(form.term) else { return (.unknown, nil, afterStartedAt) }
        let outcome = CourseEvaluationOutcome.judge(
            status: http.statusCode, location: http.value(forHTTPHeaderField: "Location"),
            response: String(data: data, encoding: .utf8) ?? "", before: before.doneByCourse,
            after: after, courseNo: form.courseNo
        )
        switch outcome {
        case .accepted:
            CourseEvaluationUnsure.clear(form.courseNo, for: signIn)
            return (.accepted, after, afterStartedAt)
        case .rejected:
            // A rejection counts only once a later read still shows the course pending.
            try? await AppClock.sleep(until: .now + .seconds(3))
            let againStartedAt = Date()
            guard let again = try? await list(form.term) else { return (.unknown, after, afterStartedAt) }
            guard again.courses.first(where: { $0.courseNo == form.courseNo })?.isDone == false else {
                return (.unknown, again, againStartedAt)
            }
            CourseEvaluationUnsure.clear(form.courseNo, for: signIn)
            return (outcome, again, againStartedAt)
        case .unknown:
            return (.unknown, after, afterStartedAt)
        }
    }

    private static func url(_ path: String) -> URL {
        URL(string: CourseEvaluationTerm.origin + path) ?? entryURL
    }

    private func parsed<Value: Sendable>(_ parse: @escaping @Sendable () throws -> Value) async throws -> Value {
        do {
            return try await Task.detached(priority: .userInitiated) { try parse() }.value
        } catch is CourseEvaluationPageChanged {
            throw CourseEvaluationError.pageChanged
        }
    }

    private func signInToService() async throws {
        let signedIn = try await SSOLoginService.ensureServiceLogin(
            session: session, serviceURL: Self.entryURL, studentId: studentId, password: password, for: signIn
        )
        guard signedIn else { throw CourseEvaluationError.notAuthenticated }
    }

    /// The cookie jar is shared, so a request of a sign-in no longer current would go out with the
    /// next account's cookies.
    private func page(_ request: URLRequest) async throws -> (String, HTTPURLResponse) {
        guard signIn.isCurrent else { throw CourseEvaluationError.notAuthenticated }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, let html = String(data: data, encoding: .utf8) else {
            throw CourseEvaluationError.invalidResponse
        }
        return (html, http)
    }

    /// A page of the service, signed in again once when the school sends it elsewhere. The service's
    /// server answers 400 to a request whose cookies pass its header limit; its cookies go then too.
    private func signedInPage(_ request: URLRequest) async throws -> (String, HTTPURLResponse) {
        let first = try await page(request)
        guard isBounced(first) else { return first }
        guard signIn.isCurrent else { throw CourseEvaluationError.notAuthenticated }
        NTUSTSessionManager.shared.dropServiceCookies(for: Self.entryURL)
        try await signInToService()
        let again = try await page(request)
        if isBounced(again) { throw CourseEvaluationError.notAuthenticated }
        return again
    }

    private func isBounced(_ page: (html: String, http: HTTPURLResponse)) -> Bool {
        page.http.url?.host != Self.host || page.http.statusCode == 400 || HTMLParser.looksLikeSSOLoginBody(page.html)
    }
}

/// Courses whose post has no known outcome. Each is held from one tap until the list shows it done.
enum CourseEvaluationUnsure {
    static func courses() -> Set<String> {
        Defaults[.courseEvaluationUnsureCourses]
    }

    static func mark(_ courseNo: String, for signIn: SignIn) {
        Defaults[.courseEvaluationUnsureCourses, for: signIn].insert(courseNo)
    }

    static func clear(_ courseNo: String, for signIn: SignIn) {
        Defaults[.courseEvaluationUnsureCourses, for: signIn].remove(courseNo)
    }

    /// Lets go of the courses the list shows done. A course the list leaves out stays held: a list
    /// read between terms may omit it, and its post may still have been saved.
    static func settle(with list: CourseEvaluationList, for signIn: SignIn) {
        let done = Set(list.courses.filter(\.isDone).map(\.courseNo))
        let held = courses()
        if !held.isDisjoint(with: done) {
            Defaults[.courseEvaluationUnsureCourses, for: signIn] = held.subtracting(done)
        }
    }

    static func forgetAccount() {
        Defaults.reset(.courseEvaluationUnsureCourses)
    }
}
