import Defaults
import Foundation

/// The signed-in student's own department, as the school names it.
nonisolated struct SchoolDepartment: Codable, Equatable, Sendable, Defaults.Serializable {
    /// The Chinese name the course catalog lists the department under; nil when the school named none.
    let name: String?
    let checkedAt: Date
    /// False once the school was asked again and named none, which keeps the name it gave before.
    var isConfirmed = true

    private static let confirmed = FreshnessPolicy(lifetime: 30 * 24 * 60 * 60)
    private static let unconfirmed = FreshnessPolicy(lifetime: 7 * 24 * 60 * 60)

    static func isDue(after last: SchoolDepartment?, now: Date) -> Bool {
        (last?.isConfirmed == true ? confirmed : unconfirmed).isDue(after: last?.checkedAt, now: now)
    }
}

/// Reads the department from the school's double major and minor system
/// (`api-poc/api/ntust/student_departments.py`), on a school session the caller has made sure of.
/// The system says it lets in only some years, and what it answers anyone else is unknown, so a
/// sign-in page in its answer is a refusal and gets no password, whose refusal would count.
enum StudentDepartmentService {
    private static let root = URL.knownGood("https://cour01.ntust.edu.tw/StudentDoubleMajor/")

    static func fetch(studentId: String, session: URLSession, for signIn: SignIn) async throws -> String? {
        let (html, url) = try await SSOLoginService.oneAtATime {
            try SSOLoginService.checkSignedIn(signIn)
            return try await SSOForms.visit(root, session: session, signIn: signIn)
        }
        guard !HTMLParser.isSSOLoginPage(html: html, url: url) else { return nil }
        var request = URLRequest(url: root.appending(path: "Announcement/QueryStudentInfo"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{}".utf8)
        let (data, response) = try await session.data(for: request)
        try SchoolServerError.check(response)
        return try name(in: data, of: studentId)
    }

    /// The answer holds the student as JSON inside a string. Another student's, from a session an
    /// earlier account left, is no answer.
    static func name(in answer: Data, of studentId: String) throws -> String? {
        struct Answer: Decodable { let serverModel: String }
        struct Student: Decodable {
            let StudentId: String
            let Department: String?
        }
        let decoder = JSONDecoder()
        guard let model = try? decoder.decode(Answer.self, from: answer).serverModel,
              let student = try? decoder.decode(Student.self, from: Data(model.utf8)) else { return nil }
        guard AuthService.normalizedStudentId(student.StudentId) == AuthService.normalizedStudentId(studentId) else {
            throw CourseServiceError.notAuthenticated
        }
        let name = student.Department?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? nil : name
    }
}
