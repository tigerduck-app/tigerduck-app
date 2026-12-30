import Foundation
import Testing
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct PenPalPairingTests {
    private static let pairing = UUID(uuidString: "0B6F2B0E-52C7-4B0C-9E0F-6A1F4C1D2E3F")!
    private static let code = "7K2M9XQ4T8RWN6C3HVPJ5YDA0B"
    private static let ming = PenPalStudent(name: "王小明", studentId: "B11300009")
    private static let start = Date(timeIntervalSince1970: 1_796_780_700)

    private static let penPal = #"""
    {"id": "0b6f2b0e-52c7-4b0c-9e0f-6a1f4c1d2e3f", "student_id": "B11300009", "name": "王小明",
     "paired_at": "2026-12-09T01:45:00.123456+00:00",
     "allows_me": {"live_class_table": true, "clubs": false, "assignments": false},
     "i_allow": {"live_class_table": true, "clubs": false, "assignments": false}}
    """#

    private static func state(_ status: String, student: Bool = false, paired: Bool = false) -> String {
        let student = student ? #"{"student_id": "B11300009", "name": "王小明"}"# : "null"
        return #"{"status": "\#(status)", "expires_at": "2026-12-09T01:55:00+00:00", "student": \#(student), "pen_pal": \#(paired ? penPal : "null")}"#
    }

    private static func refusal(_ code: String) -> String { #"{"error": "\#(code)"}"# }

    @MainActor
    private final class World {
        let base = SettingsAPIStub.uniqueBaseURL()
        let folder = FileManager.default.temporaryDirectory.appending(path: "PenPalPairingTests-\(UUID().uuidString)")
        let list: ImportedClassTableStore
        var refreshes = 0
        var blocked: PenPalPairingFailure?
        var now = PenPalPairingTests.start
        private(set) var pairing = PenPalPairingWorld()

        init() {
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [SettingsAPIStub.self]
            let base = base
            list = ImportedClassTableStore(fileURL: folder.appending(path: "imported.json"), signedInStudentId: { "B11300000" })
            pairing = PenPalPairingWorld(
                client: PenPalClient(baseURL: { base }, session: URLSession(configuration: config), auth: .signedIn { "Bearer session" }),
                refresh: { [weak self] in self?.lists(for: $0) },
                name: { [weak self] paired, nickname, signIn in
                    self?.lists(for: signIn)
                    self?.list.rename(paired.id, to: nickname, for: signIn)
                },
                blocked: { [weak self] _ in self?.blocked }
            )
        }

        private func lists(for signIn: SignIn) {
            refreshes += 1
            let allows = PenPalAPI.Allows(latestClassTable: true, clubs: false, assignments: false)
            let record = ImportedPerson.PenPal(name: "王小明", pairedAt: Date(), allowsMe: allows, iAllow: allows)
            let person = ImportedPerson(
                id: PenPalPairingTests.pairing, studentId: "B11300009", nickname: "王小明", importedAt: Date(), sharedAt: nil,
                terms: [], penPal: record
            )
            list.update(for: signIn) { people in
                if !people.contains(where: { $0.id == person.id }) { people.append(person) }
            }
        }

        deinit { try? FileManager.default.removeItem(at: folder) }

        func url(_ path: String) -> URL { URL(string: base.absoluteString + "/pen-pals/codes" + path)! }

        func answer(_ path: String, status: Int = 200, _ json: String = "") {
            SettingsAPIStub.enqueue(.init(statusCode: status, body: Data(json.utf8)), for: url(path))
        }

        func methods(_ path: String) -> [String] { SettingsAPIStub.requests(for: url(path)).compactMap(\.httpMethod) }

        var sent: Int { SettingsAPIStub.requests(under: base).count }

        func issues(_ id: UUID, minutes: Double = 10) {
            let expires = ISO8601DateFormatter().string(from: now.addingTimeInterval(minutes * 60))
            answer("", status: 201, #"""
            {"id": "\#(id.uuidString.lowercased())", "code": "\#(PenPalPairingTests.code)", "link": "HTTPS://SHARE.TIGERDUCK.APP/PENPAL/\#(PenPalPairingTests.code)", "expires_at": "\#(expires)"}
            """#)
        }

        func codeModel() -> PenPalCodeModel {
            PenPalCodeModel(signIn: testSignIn, studentId: "B11300000", world: pairing)
        }

        var nickname: String? { list.people.first { $0.id == PenPalPairingTests.pairing }?.nickname }
    }

    @Test("a pairing link gives its code in every form a share code's link is read in, and nothing else does")
    func theLink() {
        #expect(PenPalLink.code(in: "HTTPS://SHARE.TIGERDUCK.APP/PENPAL/\(Self.code)") == Self.code)
        #expect(PenPalLink.code(in: "https://share.tigerduck.app/penpal/\(Self.code.lowercased())?openExternalBrowser=1#x") == Self.code)
        for pasted in ["  https://share.tigerduck.app/PENPAL/\(Self.code)\n", "share.tigerduck.app/PENPAL/\(Self.code)/", "http://share.tigerduck.app/PENPAL/\(Self.code)"] {
            #expect(PenPalLink.code(in: pasted) == Self.code)
        }
        #expect(PenPalLink.isOne("HTTPS://SHARE.TIGERDUCK.APP/PENPAL/\(Self.code.dropLast())"))
        #expect(!PenPalLink.isOne("HTTPS://SHARE.TIGERDUCK.APP/CLASSTABLE/\(Self.code)"))
        for other in [
            "HTTPS://SHARE.TIGERDUCK.APP/PENPAL/\(Self.code.dropLast())", "HTTPS://SHARE.TIGERDUCK.APP/PENPAL/\(Self.code)0",
            "HTTPS://SHARE.TIGERDUCK.APP/PENPAL/\(Self.code.dropLast())U", "HTTPS://SHARE.TIGERDUCK.APP/CT/\(Self.code)",
            "HTTPS://EXAMPLE.COM/PENPAL/\(Self.code)", Self.code,
        ] {
            #expect(PenPalLink.code(in: other) == nil)
        }
    }

    @Test("the code's screen issues a code, names its student as the school does, shows who asks, and an accept pairs and names the pen pal once the list holds them")
    func theOwnerPairs() async throws {
        let world = World()
        let id = UUID()
        let own = "/\(id.uuidString.lowercased())"
        world.issues(id)
        world.answer("/inviter", #"{"student": {"student_id": "B11300000", "name": "陳怡君"}}"#)
        let model = world.codeModel()
        #expect(model.owner?.label == "B11300000")

        await model.poll()
        #expect(model.code == .init(id: id, link: "HTTPS://SHARE.TIGERDUCK.APP/PENPAL/\(Self.code)", expiresAt: world.now.addingTimeInterval(600)))
        let pasted = try #require(model.code?.linkToPaste)
        #expect(pasted == "https://share.tigerduck.app/PENPAL/\(Self.code)")
        #expect(PenPalLink.code(in: pasted) == Self.code)
        #expect(model.owner?.label == "陳怡君 B11300000")
        #expect(model.asker == nil)

        world.answer(own, Self.state("waiting"))
        await model.poll()
        #expect(model.asker == nil)
        world.answer(own, Self.state("asked", student: true))
        await model.poll()
        #expect(model.asker == Self.ming)

        world.answer(own + "/accept", Self.penPal)
        await model.accept()
        #expect(model.paired == PairedPenPal(id: Self.pairing, student: Self.ming))
        #expect(model.asker == nil)
        let before = world.sent
        await model.poll()
        #expect(world.sent == before)

        await model.name("  阿明 ")
        #expect(world.nickname == "阿明")
        #expect(world.refreshes >= 1)
        #expect(world.methods("/inviter") == ["POST"])
    }

    @Test("a code the backend says is gone or does not know gives way to a new one whatever the device's clock says, a refusal ends the code, and closing takes it back")
    func theOwnersCodeEnds() async throws {
        let world = World()
        let ids = [UUID(), UUID(), UUID(), UUID()]
        func own(_ index: Int) -> String { "/\(ids[index].uuidString.lowercased())" }
        world.answer("/inviter", status: 404, Self.refusal("code_not_found"))
        let model = world.codeModel()

        world.issues(ids[0], minutes: -1)
        await model.poll()
        #expect(model.code?.id == ids[0])
        #expect(model.owner?.label == "B11300000")

        world.answer(own(0), status: 404, Self.refusal("code_not_found"))
        await model.poll()
        #expect(model.code == nil)
        world.issues(ids[1])
        world.answer("/inviter", #"{"student": {"student_id": "B11300000", "name": null}}"#)
        await model.poll()
        #expect(model.code?.id == ids[1])

        world.answer(own(1), Self.state("gone"))
        await model.poll()
        #expect(model.code == nil)
        world.issues(ids[2])
        world.answer("/inviter", #"{"student": {"student_id": "B11300000", "name": null}}"#)
        await model.poll()
        #expect(model.code?.id == ids[2])

        world.answer(own(2), Self.state("asked", student: true))
        await model.poll()
        world.answer(own(2), status: 204)
        await model.refuse()
        #expect(model.asker == nil)
        #expect(model.code == nil)
        #expect(world.methods(own(2)) == ["GET", "DELETE"])

        world.issues(ids[3])
        world.answer("/inviter", #"{"student": {"student_id": "B11300000", "name": null}}"#)
        await model.poll()
        world.answer(own(3), status: 204)
        model.close()
        try await waitUntil { world.methods(own(3)) == ["DELETE"] }
        let before = world.sent
        await model.poll()
        #expect(world.sent == before)
    }

    @Test("a device that cannot pair asks the backend for nothing, and the backend's own refusal of a code stops the screen asking")
    func theOwnerCannotPair() async throws {
        let world = World()
        world.blocked = .demo
        let demo = world.codeModel()
        await demo.poll()
        #expect(demo.failure == .demo)
        #expect(world.sent == 0)

        world.blocked = nil
        world.answer("", status: 409, Self.refusal("sync_off"))
        let off = world.codeModel()
        await off.poll()
        #expect(off.failure == .needsSync)
        await off.poll()
        #expect(world.sent == 1)

        SettingsAPIStub.enqueue(.noReply, for: world.url(""))
        let offline = world.codeModel()
        await offline.poll()
        #expect(offline.failure == .unreachable)
        world.issues(UUID())
        world.answer("/inviter", status: 404, Self.refusal("code_not_found"))
        await offline.poll()
        #expect(offline.failure == nil)
        #expect(offline.code != nil)
    }

    @Test("each code the screen cannot get makes the next try wait longer, up to half a minute, and a code brings the wait back")
    func theWaitGrows() async {
        let world = World()
        let model = world.codeModel()
        #expect(model.delayBeforeNextPoll == .seconds(2))
        for seconds in [4, 8, 16, 32, 32] {
            world.answer("", status: 429, Self.refusal("too_many_pen_pal_codes"))
            await model.poll()
            #expect(model.failure == .tooManyTries)
            #expect(model.delayBeforeNextPoll == .seconds(seconds))
        }
        world.issues(UUID())
        world.answer("/inviter", status: 404, Self.refusal("code_not_found"))
        await model.poll()
        #expect(model.delayBeforeNextPoll == .seconds(2))
    }

    @Test("closing during an accept leaves the code to the accept, which takes it back when it pairs nobody", arguments: [true, false])
    func closingDuringAnAccept(pairs: Bool) async throws {
        let world = World()
        let id = UUID()
        let own = "/\(id.uuidString.lowercased())"
        world.issues(id)
        world.answer("/inviter", status: 404, Self.refusal("code_not_found"))
        world.answer(own, Self.state("asked", student: true))
        let model = world.codeModel()
        await model.poll()
        await model.poll()
        if pairs { world.answer(own + "/accept", Self.penPal) } else { SettingsAPIStub.enqueue(.noReply, for: world.url(own + "/accept")) }
        world.answer(own, status: 204)

        let accepting = Task { await model.accept() }
        await Task.yield()
        try #require(model.isAnswering)
        #expect(model.close() == nil)
        await accepting.value

        #expect((model.paired != nil) == pairs)
        #expect(model.failure == nil)
        #expect(world.methods(own) == (pairs ? ["GET"] : ["GET", "DELETE"]))
    }

    @Test("an accept that got no answer says so until it is answered, keeps the question, and gives way to what another read tells")
    func theAcceptGotNoAnswer() async throws {
        let world = World()
        let id = UUID()
        let own = "/\(id.uuidString.lowercased())"
        world.issues(id)
        world.answer("/inviter", status: 404, Self.refusal("code_not_found"))
        world.answer(own, Self.state("asked", student: true))
        let model = world.codeModel()
        await model.poll()
        await model.poll()
        SettingsAPIStub.enqueue(.noReply, for: world.url(own + "/accept"))

        await model.accept()

        world.answer(own, Self.state("asked", student: true))
        await model.poll()
        #expect(model.failure == .unreachable)
        #expect(model.asker == Self.ming)
        model.failure = nil

        SettingsAPIStub.enqueue(.noReply, for: world.url(own + "/accept"))
        await model.accept()
        world.answer(own, Self.state("paired", paired: true))
        await model.poll()
        #expect(model.failure == nil)
        #expect(model.paired?.student == Self.ming)
    }

    @Test("the demo account shows a code no backend issued, asks for nothing, and reads a pairing link as unavailable")
    func theDemoAccount() async throws {
        let world = World()
        let demo = DemoAccountTests.demoSignIn()
        let model = PenPalCodeModel(signIn: demo, studentId: "B11308964", world: PenPalPairingWorld(client: world.pairing.client))

        await model.poll()
        let code = try #require(model.code)
        #expect(code.link == "HTTPS://SHARE.TIGERDUCK.APP/PENPAL/00000000000000000000000000")
        #expect(PenPalLink.code(in: code.link) != nil)
        #expect(model.failure == nil)
        await model.poll()
        #expect(model.code == code)
        #expect(model.close() == nil)

        let request = PenPalRequest(world: PenPalPairingWorld(client: world.pairing.client))
        await request.opened(Self.code, for: demo)
        #expect(request.step == .failed(.demo))
        #expect(world.sent == 0)
    }

    @Test("an accept the backend refuses says why, and one whose request left shows the next code without a word", arguments: [
        ("request_gone", PenPalPairingFailure?.none), ("already_pen_pals", .already), ("pen_pal_unavailable", .otherSyncOff),
        ("sync_off", .needsSync), ("pen_pal_limit", .limit),
    ])
    func theOwnersAcceptIsRefused(refusal: String, failure: PenPalPairingFailure?) async throws {
        let world = World()
        let id = UUID()
        let own = "/\(id.uuidString.lowercased())"
        world.issues(id)
        world.answer("/inviter", status: 404, Self.refusal("code_not_found"))
        world.answer(own, Self.state("asked", student: true))
        let model = world.codeModel()
        await model.poll()
        await model.poll()
        #expect(model.asker == Self.ming)

        world.answer(own + "/accept", status: 409, Self.refusal(refusal))
        await model.accept()

        #expect(model.failure == failure)
        #expect(model.asker == nil)
        #expect(model.paired == nil)
        #expect((model.code == nil) == (failure == nil))
        #expect(world.refreshes == 0)
    }

    @Test("a scanned code shows whose it is, asks only on the invite, waits while the other is asked, and pairs and names the pen pal")
    func theRequesterPairs() async throws {
        let world = World()
        let request = PenPalRequest(world: world.pairing)
        world.answer("/look", Self.state("waiting", student: true))

        await request.opened(Self.code, for: testSignIn)
        #expect(request.step == .confirm(Self.ming))
        #expect(world.methods("/ask").isEmpty)
        await request.poll()
        #expect(world.methods("/look").count == 1)

        world.answer("/ask", Self.state("asked"))
        await request.invite()
        #expect(request.step == .waiting(Self.ming))
        #expect(!request.isIdle)

        world.answer("/look", Self.state("asked"))
        await request.poll()
        #expect(request.step == .waiting(Self.ming))
        SettingsAPIStub.enqueue(.noReply, for: world.url("/look"))
        await request.poll()
        #expect(request.step == .waiting(Self.ming))

        world.answer("/look", Self.state("paired", paired: true))
        await request.poll()
        #expect(request.step == .paired(PairedPenPal(id: Self.pairing, student: Self.ming)))

        await request.name("")
        #expect(request.isIdle)
        try await waitUntil { world.nickname == "王小明" }
        #expect(world.methods("/withdraw").isEmpty)
        let bodies = SettingsAPIStub.requests(under: world.base).compactMap(SettingsAPIStub.bodyData(from:))
        #expect(bodies.count == 5)
        #expect(bodies.allSatisfy { (try? JSONSerialization.jsonObject(with: $0) as? [String: String]) == ["code": Self.code] })
    }

    @Test("leaving while naming the pen pal keeps the pairing, which the list shows by the school's name")
    func leavingTheNaming() async throws {
        let world = World()
        let request = PenPalRequest(world: world.pairing)
        world.answer("/look", Self.state("waiting", student: true))
        await request.opened(Self.code, for: testSignIn)
        world.answer("/ask", Self.state("asked"))
        await request.invite()
        world.answer("/look", Self.state("paired", paired: true))
        await request.poll()
        #expect(request.step == .paired(PairedPenPal(id: Self.pairing, student: Self.ming)))

        request.cancel()
        #expect(request.isIdle)
        try await waitUntil { world.nickname == "王小明" }
        #expect(world.methods("/withdraw").isEmpty)
    }

    @Test("the link of a request under way opened again leaves the request as it is, and one of another code replaces it")
    func theSameLinkAgain() async throws {
        let world = World()
        let request = PenPalRequest(world: world.pairing)
        let model = ClassTableImportModel(
            store: world.list, signedInStudentId: { "B11300000" }, signIn: testSignIn, lookup: { _, _ in [] }, pairing: request
        )
        world.answer("/look", Self.state("waiting", student: true))
        await request.opened(Self.code, for: testSignIn)
        world.answer("/ask", Self.state("asked"))
        await request.invite()

        model.linkOpened("https://share.tigerduck.app/penpal/\(Self.code)")
        #expect(request.step == .waiting(Self.ming))
        #expect(model.linkTask == nil)
        #expect(world.methods("/withdraw").isEmpty)

        world.answer("/withdraw", status: 204)
        model.linkOpened("https://share.tigerduck.app/penpal/" + String(repeating: "1", count: 26))
        #expect(request.step == nil)
        model.cancel()
        try await waitUntil { world.methods("/withdraw").count == 1 }
    }

    @Test("leaving the wait takes the request back, leaving the confirmation sends nothing, and a refusal while waiting or in the invite's own answer says so")
    func theRequesterLeaves() async throws {
        let world = World()
        let request = PenPalRequest(world: world.pairing)
        world.answer("/look", Self.state("waiting", student: true))
        await request.opened(Self.code, for: testSignIn)
        request.cancel()
        #expect(request.isIdle)
        #expect(world.sent == 1)

        world.answer("/look", Self.state("waiting", student: true))
        world.answer("/ask", Self.state("asked"))
        world.answer("/withdraw", status: 204)
        await request.opened(Self.code, for: testSignIn)
        await request.invite()
        request.cancel()
        #expect(request.isIdle)
        try await waitUntil { world.methods("/withdraw") == ["POST"] }

        world.answer("/look", Self.state("waiting", student: true))
        world.answer("/ask", Self.state("asked"))
        world.answer("/look", Self.state("refused"))
        await request.opened(Self.code, for: testSignIn)
        await request.invite()
        await request.poll()
        #expect(request.step == .failed(.refused))
        request.cancel()
        #expect(world.methods("/withdraw") == ["POST"])

        world.answer("/look", Self.state("waiting", student: true))
        world.answer("/ask", Self.state("refused"))
        await request.opened(Self.code, for: testSignIn)
        await request.invite()
        #expect(request.step == .failed(.refused))
    }

    @Test("an answer that comes after the student left changes nothing and leaves the next code free to be read, and a sign-out ends the wait without a request")
    func lateAnswersAndASignOut() async throws {
        let world = World()
        let request = PenPalRequest(world: world.pairing)
        let gate = SettingsAPIStub.ReplyGate()
        SettingsAPIStub.enqueue(.init(statusCode: 500, body: Data(), gate: gate), for: world.url("/look"))
        let first = Task { await request.opened(Self.code, for: testSignIn) }
        try await waitUntil { world.methods("/look").count == 1 }
        #expect(!request.isIdle)

        request.cancel()
        #expect(request.isIdle)
        world.answer("/look", Self.state("waiting", student: true))
        await request.opened(Self.code, for: testSignIn)
        gate.open()
        await first.value
        #expect(request.step == .confirm(Self.ming))
        #expect(!request.isBusy)

        let account = SignInSeries()
        let signIn = account.currentSignIn
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        let base = world.base
        var pairing = world.pairing
        pairing.client = PenPalClient(
            baseURL: { base }, session: URLSession(configuration: config), auth: .signedIn(in: account) { "Bearer session" }
        )
        let other = PenPalRequest(world: pairing)
        world.answer("/look", Self.state("waiting", student: true))
        world.answer("/ask", Self.state("asked"))
        await other.opened(Self.code, for: signIn)
        await other.invite()
        #expect(other.step == .waiting(Self.ming))
        let before = world.sent
        account.end()
        await other.poll()
        #expect(other.isIdle)
        #expect(world.sent == before)
        await other.opened(Self.code, for: signIn)
        #expect(other.isIdle)
        #expect(world.sent == before)
    }

    @Test("a code the backend refuses to show or to ask with says why", arguments: [
        ("look", 404, "code_not_found", PenPalPairingFailure.codeGone), ("look", 409, "own_code", .ownCode),
        ("ask", 404, "code_not_found", .codeGone), ("ask", 409, "already_pen_pals", .already), ("ask", 409, "sync_off", .needsSync),
        ("ask", 409, "pen_pal_unavailable", .otherSyncOff), ("ask", 409, "pen_pal_limit", .limit), ("ask", 429, "too_many_pen_pal_codes", .tooManyTries),
    ])
    func theRequesterIsRefused(route: String, status: Int, refusal: String, failure: PenPalPairingFailure) async throws {
        let world = World()
        let request = PenPalRequest(world: world.pairing)
        if route == "ask" { world.answer("/look", Self.state("waiting", student: true)) }
        world.answer("/" + route, status: status, Self.refusal(refusal))

        await request.opened(Self.code, for: testSignIn)
        await request.invite()

        #expect(request.step == .failed(failure))
        #expect(world.refreshes == 0)
    }

    @Test("a device that cannot pair says so for a scanned code without asking the backend", arguments: [PenPalPairingFailure.demo, .needsSync])
    func theRequesterCannotPair(blocked: PenPalPairingFailure) async {
        let world = World()
        world.blocked = blocked
        let request = PenPalRequest(world: world.pairing)

        await request.opened(Self.code, for: testSignIn)

        #expect(request.step == .failed(blocked))
        #expect(world.sent == 0)
    }
}
