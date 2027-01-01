#if os(iOS)
import Defaults
import Foundation
import Testing
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct PenPalRequestStoreTests {
    private static let ming = UUID(uuidString: "0B6F2B0E-52C7-4B0C-9E0F-6A1F4C1D2E3F")!

    private static func received(_ id: UUID = ming, withdrawn: Bool = false) -> String {
        #"{"id": "\#(id.uuidString.lowercased())", "student_id": "B11300009", "name": "王小明", "moodle_user_id": null, "received_at": "2026-12-09T01:45:00+00:00", "withdrawn": \#(withdrawn)}"#
    }

    private static let sent =
        #"{"student_id": "B11300010", "name": null, "moodle_user_id": null, "via": "student_id", "sent_at": "2026-12-09T01:45:00+00:00"}"#

    @MainActor
    private final class World {
        let base = SettingsAPIStub.uniqueBaseURL()
        var blocked: PenPalPairingFailure?
        var refreshes = 0
        var noted: [[UUID]] = []
        let demoBlocks = DemoPenPalBlocks()
        private(set) var store = PenPalRequestStore()

        init(signIns: SignInSeries = testSignIns) {
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [SettingsAPIStub.self]
            let base = base
            store = PenPalRequestStore(
                client: PenPalClient(baseURL: { base }, session: URLSession(configuration: config), auth: .signedIn(in: signIns) { "Bearer session" }),
                demoBlocks: demoBlocks, blocked: { [weak self] _ in self?.blocked }, refreshPenPals: { [weak self] _ in self?.refreshes += 1 },
                noteReceived: { [weak self] requests, _ in self?.noted.append(requests.map(\.id)) }
            )
        }

        func url(_ path: String = "") -> URL { URL(string: base.absoluteString + "/pen-pals/requests" + path)! }

        func answer(_ path: String, status: Int = 200, _ json: String = "", gate: SettingsAPIStub.ReplyGate? = nil) {
            SettingsAPIStub.enqueue(.init(statusCode: status, body: Data(json.utf8), gate: gate), for: url(path))
        }

        func lists(received: [String] = [], sent: [String] = [], gate: SettingsAPIStub.ReplyGate? = nil) {
            answer("", #"{"received": [\#(received.joined(separator: ","))], "sent": [\#(sent.joined(separator: ","))], "version": "v"}"#, gate: gate)
        }

        var reads: Int { SettingsAPIStub.requests(for: url()).filter { $0.httpMethod == "GET" }.count }
        var received: [UUID]? { store.requests?.received.map(\.id) }
    }

    private static func with(signIns: SignInSeries = testSignIns, _ body: (World) async throws -> Void) async throws {
        try await withExclusiveRealDefaults {
            Defaults.reset(.penPalRequestsWaiting)
            defer { Defaults.reset(.penPalRequestsWaiting) }
            try await body(World(signIns: signIns))
        }
    }

    @Test("the requests are read only when the pen pal list names others than the ones held")
    func readsOnlyOnAChange() async throws {
        try await Self.with { world in
            await world.store.listed([], for: testSignIn)
            #expect(world.reads == 0)
            #expect(world.noted == [[]], "what an earlier run told of is gone")

            world.lists(received: [Self.received(), Self.received(UUID(), withdrawn: true)], sent: [Self.sent])
            await world.store.listed([Self.ming], for: testSignIn)
            #expect(world.reads == 1)
            #expect(world.store.requests?.waiting.map(\.id) == [Self.ming])
            #expect(world.store.requests?.sent.map(\.student.studentId) == ["B11300010"])
            #expect(Defaults[.penPalRequestsWaiting] == [Self.ming.uuidString])

            await world.store.listed([Self.ming], for: testSignIn)
            await world.store.listed(nil, for: testSignIn)
            #expect(world.reads == 1)
        }
    }

    @Test("a request sent to a student who is a pen pal now has the requests read again")
    func anAcceptedRequest() async throws {
        try await Self.with { world in
            world.lists(sent: [Self.sent])
            await world.store.load(for: testSignIn)
            await world.store.listed([], penPals: ["B11300009"], for: testSignIn)
            #expect(world.reads == 1)

            world.lists()
            await world.store.listed([], penPals: ["B11300009", "B11300010"], for: testSignIn)
            #expect(world.store.requests?.sent.isEmpty == true)
        }
    }

    @Test("a read that failed is made up for after a list that had not changed")
    func aFailedReadIsMadeUpFor() async throws {
        try await Self.with { world in
            world.answer("", status: 503)
            await world.store.listed([Self.ming], for: testSignIn)
            #expect(world.store.requests == nil)
            #expect(Defaults[.penPalRequestsWaiting] == [Self.ming.uuidString])

            world.lists(received: [Self.received()])
            await world.store.listed(nil, for: testSignIn)
            #expect(world.received == [Self.ming])
        }
    }

    @Test("asking by student ID says it was sent, or that it paired the two, and reads the pen pals again")
    func asking() async throws {
        try await Self.with { world in
            world.answer("", #"{"status": "sent", "pen_pal": null}"#)
            world.lists(sent: [Self.sent])
            #expect(await world.store.ask(studentId: "B11300010", for: testSignIn) == .sent)
            #expect(world.store.requests?.sent.count == 1)

            world.answer("", status: 409, #"{"error": "request_limit"}"#)
            #expect(await world.store.ask(studentId: "B11300011", for: testSignIn) == .failed(.requestLimit))
            world.blocked = .needsSync
            #expect(await world.store.ask(studentId: "B11300011", for: testSignIn) == .failed(.needsSync))
            #expect(world.refreshes == 1)
            #expect(world.store.answering.isEmpty)
        }
    }

    @Test("asking a student whose request is still being withdrawn says it was not sent")
    func askingDuringAWithdrawal() async throws {
        try await Self.with { world in
            world.lists(sent: [Self.sent])
            await world.store.load(for: testSignIn)
            let request = try #require(world.store.requests?.sent.first)
            let gate = SettingsAPIStub.ReplyGate()
            world.answer("/withdraw", status: 204, gate: gate)
            world.lists()
            async let withdrawn = world.store.withdraw(request, for: testSignIn)
            try await waitUntil { world.store.answering.contains(request.student.studentId) }
            #expect(await world.store.ask(studentId: request.student.studentId, for: testSignIn) == .failed(.unreachable))
            gate.open()
            #expect(await withdrawn == nil)
        }
    }

    @Test("a report's details are held to the backend's count of code points")
    func reportDetails() {
        let family = "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}"
        #expect(PenPalAPI.Report.limited("abc" + String(repeating: family, count: 200)) == "abc" + String(repeating: family, count: 99))
        #expect(PenPalAPI.Report.limited("騷擾訊息") == "騷擾訊息")
    }

    @Test("a request refused or blocked with a report leaves the list before the lists are read again", arguments: [false, true])
    func anAnswerWithoutARead(reported: Bool) async throws {
        try await Self.with { world in
            world.lists(received: [Self.received()], sent: [Self.sent])
            await world.store.load(for: testSignIn)
            let request = try #require(world.store.requests?.received.first)
            let gate = SettingsAPIStub.ReplyGate()
            world.answer("/refuse", status: 204)
            SettingsAPIStub.enqueue(.init(statusCode: 204, body: Data()), for: URL(string: world.base.absoluteString + "/pen-pals/reports")!)
            world.answer("", status: 503, gate: gate)

            let answer = Task {
                let report = PenPalAPI.Report(studentId: request.student.studentId, reason: .other, details: "", block: true)
                return reported ? await world.store.report(report, for: testSignIn) : await world.store.refuse(request, for: testSignIn)
            }
            try await waitUntil { world.received == [] }
            gate.open()
            #expect(await answer.value == nil)
            #expect(world.received == [])
            #expect(world.store.requests?.sent.count == 1)
            #expect(Defaults[.penPalRequestsWaiting].isEmpty)
        }
    }

    @Test("a request answered or withdrawn elsewhere is no failure, and one that did not get through says so and stays")
    func answering() async throws {
        try await Self.with { world in
            world.lists(received: [Self.received()])
            await world.store.load(for: testSignIn)
            let request = try #require(world.store.requests?.received.first)
            let accept = "/\(Self.ming.uuidString.lowercased())/accept"

            SettingsAPIStub.enqueue(.noReply, for: world.url(accept))
            #expect(await world.store.accept(request, for: testSignIn) == .unreachable)
            #expect(world.received == [Self.ming])

            world.answer(accept, status: 404, #"{"error": "request_not_found"}"#)
            world.lists()
            #expect(await world.store.accept(request, for: testSignIn) == nil)
            #expect(world.received == [])
            #expect(Defaults[.penPalRequestsWaiting].isEmpty)
            #expect(world.noted.last == [])
        }
    }

    @Test("a read that began before an answer cannot bring the answered request back")
    func aStaleRead() async throws {
        try await Self.with { world in
            world.lists(received: [Self.received()])
            await world.store.load(for: testSignIn)
            let request = try #require(world.store.requests?.received.first)
            let gate = SettingsAPIStub.ReplyGate()
            world.lists(received: [Self.received()], gate: gate)
            let read = Task { await world.store.load(for: testSignIn) }
            try await waitUntil { world.reads == 2 }

            world.answer("/refuse", status: 204)
            world.lists()
            #expect(await world.store.refuse(request, blocking: true, for: testSignIn) == nil)
            #expect(world.received == [])
            gate.open()
            _ = await read.value
            #expect(world.received == [])
        }
    }

    @Test("the requests are read with course sync off, and a read that failed then says why")
    func withoutSync() async throws {
        try await Self.with { world in
            world.blocked = .needsSync
            world.lists(received: [Self.received()])
            await world.store.load(for: testSignIn)
            #expect(world.received == [Self.ming])
            #expect(world.store.whyUnread(for: testSignIn) == .needsSync)
            world.blocked = nil
            #expect(world.store.whyUnread(for: testSignIn) == .unreachable)
        }
    }

    @Test("an answer that ends after a sign-out leaves the next account's own under way, and a report is not told as sent meanwhile")
    func anAnswerOfAnEarlierSignIn() async throws {
        let account = SignInSeries()
        try await Self.with(signIns: account) { world in
            let first = account.currentSignIn
            let request = PenPalAPI.Requests.Received(
                id: Self.ming, student: .init(studentId: "B11300009", name: "王小明"), receivedAt: Date(), withdrawn: false
            )
            let gates = [SettingsAPIStub.ReplyGate(), SettingsAPIStub.ReplyGate()]
            for gate in gates { world.answer("/refuse", status: 204, gate: gate) }
            let refuses = { SettingsAPIStub.requests(for: world.url("/refuse")).count }
            let earlier = Task { await world.store.refuse(request, for: first) }
            try await waitUntil { refuses() == 1 }
            account.end()
            world.store.forget()
            let next = account.currentSignIn
            let later = Task { await world.store.refuse(request, for: next) }
            try await waitUntil { refuses() == 2 }

            gates[0].open()
            _ = await earlier.value
            #expect(world.store.answering == ["B11300009"])
            let report = PenPalAPI.Report(studentId: "B11300009", reason: .other, details: "", block: false)
            #expect(await world.store.report(report, for: next) == .unreachable)

            world.lists()
            gates[1].open()
            _ = await later.value
            #expect(world.store.answering.isEmpty)
        }
    }

    @Test("the demo account's requests are answered on this device alone")
    func theDemoAccount() async throws {
        try await Self.with { world in
            let demo = DemoAccountTests.demoSignIn()
            let request = PenPalAPI.Requests.Received(
                id: Self.ming, student: .init(studentId: "B11300009", name: "王小明"), receivedAt: Date(), withdrawn: false
            )
            world.store.show(.init(received: [request]), for: demo)
            #expect(await world.store.accept(request, for: demo) == .unavailableInDemo)
            #expect(await world.store.refuse(request, for: demo) == nil)
            #expect(world.received == [])
            #expect(world.demoBlocks.blocks.isEmpty)

            world.store.show(.init(received: [request]), for: demo)
            #expect(await world.store.refuse(request, blocking: true, for: demo) == nil)
            #expect(world.received == [])
            #expect(world.demoBlocks.blocks == [.init(studentId: "B11300009", name: "王小明")])
            #expect(SettingsAPIStub.requests(under: world.base).isEmpty)
        }
    }
}
#endif
