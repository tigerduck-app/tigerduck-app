import Foundation

/// The backend's reader of the course evaluation captcha, `POST /v4/course-evaluations/captcha`
/// (https://github.com/tigerduck-app/tigerduck-backend/blob/main/docs/api-v4.md). Only the image
/// goes there; the answers stay on the device.
nonisolated struct CourseEvaluationCaptchaClient: Sendable {
    private let backend: BackendClient

    init(backend: BackendClient = BackendClient(auth: .account)) {
        self.backend = backend
    }

    /// The captcha's four digits, or nil when the reader is not sure of every digit. Throws when the
    /// backend reads nothing: it is down, or the account has used its reads.
    func read(_ png: Data, for signIn: SignIn) async throws -> String? {
        struct Answer: Decodable {
            let code: String?
        }
        var request = BackendRequest("POST", "course-evaluations", "captcha").sent(for: signIn)
        request.body = png
        request.headers["Content-Type"] = "image/png"
        request.timeout = 15
        let code = try await backend.send(request, as: Answer.self).code
        return code?.wholeMatch(of: #/[0-9]{4}/#) != nil ? code : nil
    }
}
