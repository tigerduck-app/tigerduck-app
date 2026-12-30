import Foundation

/// The backend's pen pal routes
/// (https://github.com/tigerduck-app/tigerduck-backend/blob/main/docs/api-v4.md). A refusal it names
/// is thrown as a `PenPalAPI.Refusal`, every other failure as the backend client throws it. A
/// pairing code and a student ID travel only in a body, since request paths are logged.
nonisolated struct PenPalClient: Sendable {
    private let backend: BackendClient

    init(backend: BackendClient) {
        self.backend = backend
    }

    init(
        baseURL: @escaping @Sendable () -> URL = { PushServerConfig.resolveServerURL() },
        session: URLSession = BackendClient.session,
        auth: BackendAuth = .account
    ) {
        self.init(backend: BackendClient(baseURL: baseURL, session: session, auth: auth))
    }

    /// The list with its ETag, or nil when it is still the one `etag` came with.
    func list(etag: String?, for signIn: SignIn) async throws -> (list: PenPalAPI.List, etag: String?)? {
        try await refusing {
            let request = BackendRequest("GET", "pen-pals").sent(for: signIn)
            guard let answer = try await backend.revalidate(request, etag: etag) else { return nil }
            do {
                return (try BackendClient.decoder.decode(PenPalAPI.List.self, from: answer.copy.body), answer.copy.etag)
            } catch {
                throw PushAPIError.decodingFailed(error)
            }
        }
    }

    func classTable(of id: UUID, for signIn: SignIn) async throws -> PenPalAPI.ClassTable {
        try await send(BackendRequest("GET", segments: Self.path(id, "class-table")), for: signIn)
    }

    func clubs(of id: UUID, for signIn: SignIn) async throws -> PenPalAPI.Clubs {
        try await send(BackendRequest("GET", segments: Self.path(id, "clubs")), for: signIn)
    }

    func assignments(of id: UUID, for signIn: SignIn) async throws -> PenPalAPI.Assignments {
        try await send(BackendRequest("GET", segments: Self.path(id, "assignments")), for: signIn)
    }

    func allow(_ change: PenPalAPI.AllowChange, of id: UUID, for signIn: SignIn) async throws -> PenPalAPI.PenPal {
        try await send(BackendRequest("PATCH", segments: Self.path(id)).json(["allow": change]), for: signIn)
    }

    func end(_ id: UUID, blocking: Bool = false, for signIn: SignIn) async throws {
        var request = BackendRequest("DELETE", segments: Self.path(id))
        if blocking { request.query = [URLQueryItem(name: "block", value: "true")] }
        try await run(request, for: signIn)
    }

    func link(for signIn: SignIn) async throws -> PenPalAPI.OwnLink {
        try await send(BackendRequest("GET", "pen-pals", "link"), for: signIn)
    }

    func resetLink(for signIn: SignIn) async throws -> PenPalAPI.OwnLink {
        try await send(BackendRequest("POST", "pen-pals", "link", "reset"), for: signIn)
    }

    func requests(for signIn: SignIn) async throws -> PenPalAPI.Requests {
        try await send(BackendRequest("GET", "pen-pals", "requests"), for: signIn)
    }

    func request(studentId: String, for signIn: SignIn) async throws -> PenPalAPI.SentRequest {
        try await send(BackendRequest("POST", "pen-pals", "requests").json(["student_id": studentId]), for: signIn)
    }

    func withdrawRequest(to studentId: String, for signIn: SignIn) async throws {
        try await run(BackendRequest("POST", "pen-pals", "requests", "withdraw").json(["student_id": studentId]), for: signIn)
    }

    func acceptRequest(_ id: UUID, for signIn: SignIn) async throws -> PenPalAPI.PenPal {
        try await send(BackendRequest("POST", segments: ["pen-pals", "requests", id.uuidString.lowercased(), "accept"]), for: signIn)
    }

    func refuseRequest(from studentId: String, blocking: Bool, for signIn: SignIn) async throws {
        struct Body: Encodable { let student_id: String, block: Bool }
        let body = Body(student_id: studentId, block: blocking)
        try await run(BackendRequest("POST", "pen-pals", "requests", "refuse").json(body), for: signIn)
    }

    func blocks(for signIn: SignIn) async throws -> [PenPalAPI.Block] {
        let answer: PenPalAPI.Blocks = try await send(BackendRequest("GET", "pen-pals", "blocks"), for: signIn)
        return answer.blocks
    }

    func unblock(_ studentId: String, for signIn: SignIn) async throws {
        try await run(BackendRequest("POST", "pen-pals", "blocks", "remove").json(["student_id": studentId]), for: signIn)
    }

    func report(_ report: PenPalAPI.Report, for signIn: SignIn) async throws {
        try await run(BackendRequest("POST", "pen-pals", "reports").json(report), for: signIn)
    }

    func issueCode(for signIn: SignIn) async throws -> PenPalAPI.IssuedCode {
        try await send(BackendRequest("POST", "pen-pals", "codes"), for: signIn)
    }

    /// The owner of a live code as the share page reads it. No other route tells a student the
    /// name the school holds for them.
    func owner(of code: String, for signIn: SignIn) async throws -> PenPalAPI.Student {
        let answer: PenPalAPI.Inviter = try await send(
            BackendRequest("POST", "pen-pals", "codes", "inviter").json(["code": code]), for: signIn
        )
        return answer.student
    }

    /// The caller's own code, by the ID it was issued with.
    func code(_ id: UUID, for signIn: SignIn) async throws -> PenPalAPI.CodeState {
        try await send(BackendRequest("GET", segments: Self.codePath(id)), for: signIn)
    }

    func accept(_ id: UUID, for signIn: SignIn) async throws -> PenPalAPI.PenPal {
        try await send(BackendRequest("POST", segments: Self.codePath(id) + ["accept"]), for: signIn)
    }

    /// Takes the caller's own code back, or refuses the request it holds.
    func takeBack(_ id: UUID, for signIn: SignIn) async throws {
        try await run(BackendRequest("DELETE", segments: Self.codePath(id)), for: signIn)
    }

    func look(_ code: String, for signIn: SignIn) async throws -> PenPalAPI.CodeState {
        try await send(BackendRequest("POST", "pen-pals", "codes", "look").json(["code": code]), for: signIn)
    }

    func ask(_ code: String, for signIn: SignIn) async throws -> PenPalAPI.CodeState {
        try await send(BackendRequest("POST", "pen-pals", "codes", "ask").json(["code": code]), for: signIn)
    }

    func withdraw(_ code: String, for signIn: SignIn) async throws {
        try await run(BackendRequest("POST", "pen-pals", "codes", "withdraw").json(["code": code]), for: signIn)
    }

    private static func path(_ id: UUID, _ rest: String...) -> [String] {
        ["pen-pals", id.uuidString.lowercased()] + rest
    }

    private static func codePath(_ id: UUID) -> [String] {
        ["pen-pals", "codes", id.uuidString.lowercased()]
    }

    private func send<Response: Decodable>(_ request: BackendRequest, for signIn: SignIn) async throws -> Response {
        try await refusing { try await backend.send(request.sent(for: signIn), as: Response.self) }
    }

    private func run(_ request: BackendRequest, for signIn: SignIn) async throws {
        try await refusing { _ = try await backend.send(request.sent(for: signIn)) }
    }

    private func refusing<Answer>(_ body: () async throws -> Answer) async throws -> Answer {
        do {
            return try await body()
        } catch let error as PushAPIError {
            throw error.code.flatMap(PenPalAPI.Refusal.init) ?? error
        }
    }
}
