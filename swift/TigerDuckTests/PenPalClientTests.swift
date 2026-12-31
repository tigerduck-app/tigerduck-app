import Foundation
import Testing
@testable import TigerDuck

@Suite("Pen pal client")
struct PenPalClientTests {
    private static let pairing = UUID(uuidString: "0B6F2B0E-52C7-4B0C-9E0F-6A1F4C1D2E3F")!
    private static let code = "7K2M9XQ4T8RWN6C3HVPJ5YDA0B"

    private struct Backend {
        let base = SettingsAPIStub.uniqueBaseURL()
        let client: PenPalClient

        init() {
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [SettingsAPIStub.self]
            let base = base
            client = PenPalClient(
                baseURL: { base }, session: URLSession(configuration: config), auth: .signedIn { "Bearer session" }
            )
        }

        func url(_ path: String) -> URL { URL(string: base.absoluteString + path)! }

        func answer(_ path: String, status: Int = 200, _ json: String, headers: [String: String] = [:]) {
            SettingsAPIStub.enqueue(
                .init(statusCode: status, body: Data(json.utf8), headerFields: headers), for: url(path)
            )
        }

        func body(of path: String) -> [String: Any] {
            let request = SettingsAPIStub.requests(for: url(path)).last
            let data = request.flatMap(SettingsAPIStub.bodyData(from:)) ?? Data()
            return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        }
    }

    private static func penPal(listed: Bool) -> String {
        let extra = listed
            ? #", "paused": true, "paused_by": "them", "versions": {"class_table": "a1", "clubs": "0", "assignments": "0"}"#
            : ""
        return #"""
        {"id": "0b6f2b0e-52c7-4b0c-9e0f-6a1f4c1d2e3f", "student_id": "B11234568", "name": "王小明",
         "paired_at": "2026-12-09T01:45:00.123456+00:00",
         "moodle_user_id": 42, "paired_by_me": false,
         "allows_me": {"live_class_table": true, "latest_class_table": false, "past_class_tables": true, "clubs": false, "assignments": false},
         "i_allow": {"live_class_table": true, "clubs": true, "assignments": false}\#(extra)}
        """#
    }

    @Test("the list is read with its ETag, and a 304 keeps the copy")
    func listIsConditional() async throws {
        let backend = Backend()
        backend.answer("/pen-pals", #"{"pen_pals": [\#(Self.penPal(listed: true))], "version": "v1"}"#, headers: ["ETag": "\"v1\""])
        backend.answer("/pen-pals", status: 304, "")

        let first = try #require(try await backend.client.list(etag: nil, for: testSignIn))
        let second = try await backend.client.list(etag: first.etag, for: testSignIn)

        let penPal = try #require(first.list.penPals.first)
        #expect(first.etag == "\"v1\"")
        #expect(penPal.id == Self.pairing)
        #expect(penPal.name == "王小明")
        #expect(abs(penPal.pairedAt.timeIntervalSince1970 - 1_796_780_700.123) < 0.01)
        #expect((penPal.moodleUserId, penPal.pairedByMe) == (42, false))
        #expect(penPal.allowsMe == PenPalAPI.Allows(latestClassTable: false, pastClassTables: true, clubs: false, assignments: false))
        #expect(
            penPal.iAllow == PenPalAPI.Allows(latestClassTable: true, pastClassTables: true, clubs: true, assignments: false),
            "a backend with one switch shares every term"
        )
        #expect(penPal.paused)
        #expect(penPal.pausedBy == .them)
        #expect(penPal.versions == PenPalAPI.Versions(classTable: "a1", clubs: PenPalAPI.Versions.refused, assignments: "0"))
        #expect(second == nil)
        let requests = SettingsAPIStub.requests(for: backend.url("/pen-pals"))
        #expect(requests.last?.value(forHTTPHeaderField: "If-None-Match") == "\"v1\"")
        #expect(requests.first?.value(forHTTPHeaderField: "Authorization") == "Bearer session")
    }

    @Test("a pairing's own answer, which has no pause or versions, reads as not paused")
    func aNewPairingIsNotPaused() async throws {
        let backend = Backend()
        let path = "/pen-pals/\(Self.pairing.uuidString.lowercased())"
        backend.answer(path, Self.penPal(listed: false))

        let penPal = try await backend.client.allow(PenPalAPI.AllowChange(clubs: true), of: Self.pairing, for: testSignIn)

        #expect(!penPal.paused)
        #expect(penPal.pausedBy == nil)
        #expect(penPal.versions == nil)
        #expect(SettingsAPIStub.requests(for: backend.url(path)).last?.httpMethod == "PATCH")
        #expect(backend.body(of: path)["allow"] as? [String: Bool] == ["clubs": true])
    }

    @Test("the three reads decode what the other student shares")
    func readsWhatIsShared() async throws {
        let backend = Backend()
        let path = "/pen-pals/\(Self.pairing.uuidString.lowercased())"
        backend.answer(path + "/class-table", #"""
        {"terms": [{"semester": "1151", "courses": [{"course_no": "CS3001301", "color": "#D35400"}, {"course_no": "EE1010002", "color": null}]}], "version": "a1"}
        """#)
        backend.answer(path + "/clubs", ##"{"clubs": [{"id": 93, "color": "#2ECC71"}], "version": "b1"}"##)
        backend.answer(path + "/assignments", #"""
        {"assignments": [{"id": 4411, "semester": "1151", "course_no": "CS3001301", "title": "HW 3",
          "due_at": "2026-12-20T15:59:00+00:00", "cutoff_at": null, "description": "Read chapter 5.", "done": false}], "version": "c1"}
        """#)

        let table = try await backend.client.classTable(of: Self.pairing, for: testSignIn)
        let clubs = try await backend.client.clubs(of: Self.pairing, for: testSignIn)
        let assignments = try await backend.client.assignments(of: Self.pairing, for: testSignIn)

        #expect(table.version == "a1")
        #expect(table.terms.first?.courses.map(\.courseNo) == ["CS3001301", "EE1010002"])
        #expect(table.terms.first?.courses.map(\.color) == ["#D35400", nil])
        #expect(clubs.clubs == [PenPalAPI.Clubs.Club(id: 93, color: "#2ECC71")])
        let assignment = try #require(assignments.assignments.first)
        #expect(assignment.id == 4411)
        #expect(assignment.dueAt != nil)
        #expect(assignment.cutoffAt == nil)
        #expect(!assignment.done)
    }

    @Test("a refusal the backend names is thrown by its name, and any other failure as it came")
    func namedRefusals() async throws {
        let backend = Backend()
        let path = "/pen-pals/\(Self.pairing.uuidString.lowercased())/class-table"
        backend.answer(path, status: 409, #"{"error": "paused", "message": "Paused."}"#)
        backend.answer(path, status: 403, #"{"error": "class_table_frozen", "message": "Frozen."}"#)
        backend.answer(path, status: 500, #"{"error": "internal", "message": "?"}"#)

        await #expect(throws: PenPalAPI.Refusal.paused) {
            try await backend.client.classTable(of: Self.pairing, for: testSignIn)
        }
        await #expect(throws: PenPalAPI.Refusal.classTableFrozen) {
            try await backend.client.classTable(of: Self.pairing, for: testSignIn)
        }
        await #expect(throws: PushAPIError.self) {
            try await backend.client.classTable(of: Self.pairing, for: testSignIn)
        }
    }

    @Test("a pairing code is sent in the body, never in the path")
    func aCodeTravelsInTheBody() async throws {
        let backend = Backend()
        let state = #"{"status": "waiting", "expires_at": "2026-12-09T01:55:00+00:00", "student": {"student_id": "B11234567", "name": null}, "pen_pal": null}"#
        backend.answer("/pen-pals/codes/look", state)
        backend.answer("/pen-pals/codes/ask", #"{"status": "asked", "expires_at": "2026-12-09T01:55:00+00:00", "student": null, "pen_pal": null}"#)
        backend.answer("/pen-pals/codes/withdraw", status: 204, "")

        let seen = try await backend.client.look(Self.code, for: testSignIn)
        let asked = try await backend.client.ask(Self.code, for: testSignIn)
        try await backend.client.withdraw(Self.code, for: testSignIn)

        #expect(seen.status == .waiting)
        #expect(seen.student == PenPalAPI.Student(studentId: "B11234567", name: nil))
        #expect(asked.status == .asked)
        for path in ["/pen-pals/codes/look", "/pen-pals/codes/ask", "/pen-pals/codes/withdraw"] {
            #expect(backend.body(of: path)["code"] as? String == Self.code)
        }
        let paths = SettingsAPIStub.requests(under: backend.base).compactMap { $0.url?.absoluteString }
        #expect(paths.count == 3)
        #expect(!paths.contains { $0.contains(Self.code) })
    }

    @Test("a pairing is ended by its ID, and the ending can block the other student")
    func endingAPairing() async throws {
        let backend = Backend()
        let pairing = "/pen-pals/\(Self.pairing.uuidString.lowercased())"
        backend.answer(pairing, status: 204, "")
        backend.answer(pairing + "?block=true", status: 204, "")

        try await backend.client.end(Self.pairing, for: testSignIn)
        try await backend.client.end(Self.pairing, blocking: true, for: testSignIn)

        let sent = SettingsAPIStub.requests(under: backend.base)
        #expect(sent.map(\.httpMethod) == ["DELETE", "DELETE"])
        #expect(sent.map { $0.url?.query() } == [nil, "block=true"])
    }

    @Test("a student ID is sent in the body, never in the path")
    func aStudentIdTravelsInTheBody() async throws {
        let backend = Backend()
        for path in ["requests/withdraw", "requests/refuse", "blocks/remove", "reports"] { backend.answer("/pen-pals/" + path, status: 204, "") }
        backend.answer("/pen-pals/requests", #"{"status": "sent", "pen_pal": null}"#)

        #expect(try await backend.client.request(studentId: "B11234568", for: testSignIn).penPal == nil)
        try await backend.client.withdrawRequest(to: "B11234568", for: testSignIn)
        try await backend.client.refuseRequest(from: "B11234568", blocking: true, for: testSignIn)
        try await backend.client.unblock("B11234568", for: testSignIn)
        try await backend.client.report(
            .init(studentId: "B11234568", reason: .impersonation, details: "x", block: false), for: testSignIn
        )

        #expect(backend.body(of: "/pen-pals/requests/refuse")["block"] as? Bool == true)
        #expect(backend.body(of: "/pen-pals/reports")["reason"] as? String == "impersonation")
        #expect(backend.body(of: "/pen-pals/reports")["block"] as? Bool == false)
        let sent = SettingsAPIStub.requests(under: backend.base)
        #expect(sent.count == 5)
        #expect(sent.allSatisfy { $0.url?.absoluteString.contains("B11234568") == false })
        for request in sent {
            let body = try #require(SettingsAPIStub.bodyData(from: request))
            #expect(String(decoding: body, as: UTF8.self).contains("B11234568"))
        }
    }

    @Test("a request for a sign-in that ended is not sent")
    func anEndedSignInSendsNothing() async throws {
        let backend = Backend()

        await #expect(throws: PushAPIError.self) {
            try await backend.client.list(etag: nil, for: endedTestSignIn)
        }
        #expect(SettingsAPIStub.requests(under: backend.base).isEmpty)
    }
}
