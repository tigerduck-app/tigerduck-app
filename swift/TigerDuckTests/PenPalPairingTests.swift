import Foundation
import Testing
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct PenPalPairingTests {
    private static let code = "7K2M9XQ4T8RWN6C3HVPJ5YDA0B"
    private static let ming = PenPalStudent(name: "王小明", studentId: "B11300009")

    private static let penPal = #"""
    {"id": "0b6f2b0e-52c7-4b0c-9e0f-6a1f4c1d2e3f", "student_id": "B11300009", "name": "王小明",
     "paired_at": "2026-12-09T01:45:00.123456+00:00",
     "allows_me": {"live_class_table": true, "clubs": false, "assignments": false},
     "i_allow": {"live_class_table": true, "clubs": false, "assignments": false}}
    """#

    private static func state(_ status: String, student: Bool = false, paired: Bool = false, persistent: Bool = false) -> String {
        let student = student ? #"{"student_id": "B11300009", "name": "王小明"}"# : "null"
        return #"{"status": "\#(status)", "expires_at": "2026-12-09T01:55:00+00:00", "student": \#(student), "pen_pal": \#(paired ? penPal : "null"), "persistent": \#(persistent)}"#
    }

    private static func refusal(_ code: String) -> String { #"{"error": "\#(code)"}"# }

    @MainActor
    private final class World {
        let base = SettingsAPIStub.uniqueBaseURL()
        let folder = FileManager.default.temporaryDirectory.appending(path: "PenPalPairingTests-\(UUID().uuidString)")
        let list: ImportedClassTableStore
        var refreshes = 0
        var blocked: PenPalPairingFailure?
        private(set) var pairing = PenPalPairingWorld()

        init() {
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [SettingsAPIStub.self]
            let base = base
            list = ImportedClassTableStore(fileURL: folder.appending(path: "imported.json"), signedInStudentId: { "B11300000" })
            pairing = PenPalPairingWorld(
                client: PenPalClient(baseURL: { base }, session: URLSession(configuration: config), auth: .signedIn { "Bearer session" }),
                refresh: { [weak self] _ in self?.refreshes += 1 },
                blocked: { [weak self] _ in self?.blocked }
            )
        }

        deinit { try? FileManager.default.removeItem(at: folder) }

        func url(_ path: String) -> URL { URL(string: base.absoluteString + "/pen-pals/codes" + path)! }

        func answer(_ path: String, status: Int = 200, _ json: String = "") {
            SettingsAPIStub.enqueue(.init(statusCode: status, body: Data(json.utf8)), for: url(path))
        }

        func methods(_ path: String) -> [String] { SettingsAPIStub.requests(for: url(path)).compactMap(\.httpMethod) }

        var sent: Int { SettingsAPIStub.requests(under: base).count }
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

    @Test("the demo account shows a link no backend issued, asks for nothing, and reads a pairing link as unavailable")
    func theDemoAccount() async throws {
        let world = World()
        let demo = DemoAccountTests.demoSignIn()
        let model = PenPalLinkModel(signIn: demo, studentId: "B11308964", world: PenPalPairingWorld(client: world.pairing.client))
        await model.load()
        #expect(model.link == "HTTPS://SHARE.TIGERDUCK.APP/PENPAL/00000000000000000000000000")
        #expect(model.link.flatMap(PenPalLink.code) != nil)
        #expect(model.owner?.name?.isEmpty == false)
        #expect(model.owner?.studentId == "B11308964")
        #expect(model.failure == nil)
        #expect(await model.reset() == .unavailableInDemo)

        let request = PenPalRequest(world: PenPalPairingWorld(client: world.pairing.client))
        await request.opened(Self.code, for: demo)
        #expect(request.step == .failed(.demo))
        #expect(world.sent == 0)
    }

    @Test("a scanned code shows whose it is, asks only on the invite, waits while the other is asked, and reads the new pen pal once paired")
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
        #expect(request.step == .paired)
        try await waitUntil { world.refreshes == 1 }
        #expect(world.methods("/withdraw").isEmpty)
        let bodies = SettingsAPIStub.requests(under: world.base).compactMap(SettingsAPIStub.bodyData(from:))
        #expect(bodies.count == 5)
        #expect(bodies.allSatisfy { (try? JSONSerialization.jsonObject(with: $0) as? [String: String]) == ["code": Self.code] })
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

    @Test("a link's owner is shown each time, and asking leaves a request without a wait to take back", arguments: ["waiting", "asked"])
    func aLinkLeavesARequest(status: String) async throws {
        let world = World()
        let request = PenPalRequest(world: world.pairing)
        world.answer("/look", Self.state(status, student: true, persistent: true))
        await request.opened(Self.code, for: testSignIn)
        #expect(request.step == .confirm(Self.ming))

        world.answer("/ask", Self.state("asked", student: true, persistent: true))
        world.answer("/look", Self.state("asked", student: true, persistent: true))
        await request.invite()
        #expect(request.step == .sent)

        request.cancel()
        #expect(world.methods("/withdraw").isEmpty)
        #expect(world.refreshes == 0)
    }

    @Test("asking by a link the other student's request waits for pairs the two, and a look lost after the ask still reads as sent")
    func aLinkPairsAtOnce() async throws {
        let world = World()
        let request = PenPalRequest(world: world.pairing)
        for lost in [false, true] {
            world.answer("/look", Self.state("waiting", student: true, persistent: true))
            await request.opened(Self.code, for: testSignIn)
            world.answer("/ask", Self.state("asked", student: true, persistent: true))
            if lost {
                SettingsAPIStub.enqueue(.noReply, for: world.url("/look"))
            } else {
                world.answer("/look", Self.state("paired", student: true, paired: true, persistent: true))
            }
            await request.invite()
            #expect(request.step == (lost ? .sent : .paired))
            request.cancel()
        }
        try await waitUntil { world.refreshes == 1 }
        #expect(world.methods("/ask").count == 2)
    }

    @Test("the link of a pen pal says they are one already")
    func aPenPalsLink() async throws {
        let world = World()
        let request = PenPalRequest(world: world.pairing)
        world.answer("/look", Self.state("paired", student: true, paired: true, persistent: true))
        await request.opened(Self.code, for: testSignIn)
        #expect(request.step == .failed(.already))
    }
}
