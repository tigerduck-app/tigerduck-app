#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct PenPalSwitchesTests {
    private static let ming = UUID(uuidString: "0B6F2B0E-52C7-4B0C-9E0F-6A1F4C1D2E3F")!
    private static let path = "/pen-pals/\(ming.uuidString.lowercased())"
    private static let off = PenPalAPI.Allows(latestClassTable: true, clubs: false, assignments: false)

    private static func answer(clubs: Bool) -> String {
        #"""
        {"id": "\#(ming.uuidString.lowercased())", "student_id": "B11300009", "name": "王小明",
         "paired_at": "2026-12-09T01:45:00.123456+00:00",
         "allows_me": {"live_class_table": true, "clubs": false, "assignments": false},
         "i_allow": {"latest_class_table": true, "past_class_tables": false, "clubs": \#(clubs), "assignments": false}}
        """#
    }

    @MainActor
    private final class Reads {
        var count = 0
    }

    private final class World {
        let base = SettingsAPIStub.uniqueBaseURL()
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("PenPalSwitchesTests-\(UUID().uuidString)", isDirectory: true)
        let list: ImportedClassTableStore
        let person: ImportedPerson
        let changes: PenPalChanges
        let model: PenPalSwitchesModel
        let reads: Reads
        let demoBlocks: DemoPenPalBlocks

        @MainActor
        init(session: String? = "Bearer session", isConnected: Bool = true) {
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [SettingsAPIStub.self]
            let base = base
            let reads = Reads()
            self.reads = reads
            demoBlocks = DemoPenPalBlocks()
            list = ImportedClassTableStore(
                fileURL: folder.appendingPathComponent("imported_class_tables.json"), signedInStudentId: { "B11300000" }
            )
            let penPal = ImportedPerson(
                id: PenPalSwitchesTests.ming, studentId: "B11300009", nickname: "阿明", importedAt: Date(), sharedAt: nil, terms: [],
                penPal: ImportedPerson.PenPal(name: "王小明", pairedAt: Date(), allowsMe: PenPalSwitchesTests.off, iAllow: PenPalSwitchesTests.off)
            )
            person = penPal
            let copy = ImportedPerson(id: UUID(), studentId: "B11300010", nickname: "Copy", importedAt: Date(), sharedAt: nil, terms: [])
            list.update(for: testSignIn, penPalsETag: .some("\"v1\"")) { $0 = [penPal, copy] }
            let client = PenPalClient(baseURL: { base }, session: URLSession(configuration: config), auth: .signedIn { session })
            changes = PenPalChanges(list: list, client: client, demoBlocks: demoBlocks) { [reads] _ in reads.count += 1 }
            model = PenPalSwitchesModel(changes: changes) { isConnected }
        }

        deinit { try? FileManager.default.removeItem(at: folder) }

        var url: URL { URL(string: base.absoluteString + PenPalSwitchesTests.path)! }

        func answer(status: Int = 200, _ json: String = "", gate: SettingsAPIStub.ReplyGate? = nil) {
            SettingsAPIStub.enqueue(.init(statusCode: status, body: Data(json.utf8), gate: gate), for: url)
        }

        @MainActor
        var iAllow: PenPalAPI.Allows? { list.people.first { $0.id == PenPalSwitchesTests.ming }?.penPal?.iAllow }
    }

    @Test("a switch shows what was asked while it is sent, takes no second change meanwhile, and is stored from the answer")
    func aSwitchIsSent() async throws {
        let world = World()
        let gate = SettingsAPIStub.ReplyGate()
        world.answer(Self.answer(clubs: true), gate: gate)

        let sent = try #require(world.model.set(.clubs, to: true, of: Self.ming, from: Self.off, for: testSignIn))
        #expect(world.model.isBusy)
        #expect(world.model.shown(Self.off).clubs)
        #expect(world.model.set(.assignments, to: true, of: Self.ming, from: Self.off, for: testSignIn) == nil)
        #expect(world.iAllow?.clubs == false)
        gate.open()
        await sent.value

        #expect(!world.model.isBusy)
        #expect(!world.model.showsFailed)
        #expect(world.iAllow == PenPalAPI.Allows(latestClassTable: true, clubs: true, assignments: false))
        #expect((world.list.penPalsETag, world.reads.count) == (nil, 1))
        let request = try #require(SettingsAPIStub.requests(for: world.url).last)
        let body = try JSONSerialization.jsonObject(with: try #require(SettingsAPIStub.bodyData(from: request))) as? [String: [String: Bool]]
        #expect(request.httpMethod == "PATCH")
        #expect(body == ["allow": ["clubs": true]])
    }

    @Test("a switch the backend did not take goes back and says so")
    func aSwitchThatFailed() async throws {
        let world = World()
        SettingsAPIStub.enqueue(.noReply, for: world.url)

        await world.model.set(.clubs, to: true, of: Self.ming, from: Self.off, for: testSignIn)?.value

        #expect(world.model.showsFailed && world.model.failure == .offline)
        #expect(!world.model.shown(Self.off).clubs)
        #expect(world.iAllow == Self.off)
        #expect((world.list.penPalsETag, world.reads.count) == ("\"v1\"", 0))
    }

    @Test("a refusal that is not about the network says the change or the ending failed")
    func aRefusal() async throws {
        let world = World()
        world.answer(status: 400, #"{"error": "bad_request"}"#)
        await world.model.set(.clubs, to: true, of: Self.ming, from: Self.off, for: testSignIn)?.value
        #expect(world.model.showsFailed && world.model.failure == .change)

        world.model.showsFailed = false
        #expect(world.model.failure == .change)
        world.answer(status: 400, #"{"error": "bad_request"}"#)
        await world.model.end(world.person, for: testSignIn)?.value
        #expect(world.model.showsFailed && world.model.failure == .end)
        #expect(world.list.people.map(\.nickname) == ["阿明", "Copy"])
    }

    @Test("a session that could not be renewed reads as no connection only while the device is offline")
    func noSessionOffline() async throws {
        let offline = World(session: nil, isConnected: false)
        await offline.model.set(.clubs, to: true, of: Self.ming, from: Self.off, for: testSignIn)?.value
        #expect(offline.model.showsFailed && offline.model.failure == .offline)

        let online = World(session: nil)
        await online.model.end(online.person, for: testSignIn)?.value
        #expect(online.model.showsFailed && online.model.failure == .end)
    }

    @Test("a switch for a pairing the backend no longer knows takes the pen pal off the list")
    func aSwitchForAnEndedPairing() async throws {
        let world = World()
        world.answer(status: 404, #"{"error": "pen_pal_not_found"}"#)

        await world.model.set(.clubs, to: true, of: Self.ming, from: Self.off, for: testSignIn)?.value

        #expect(!world.model.showsFailed)
        #expect(world.list.people.map(\.nickname) == ["Copy"])
        #expect(world.reads.count == 1)
    }

    @Test("the demo account's pen pal takes a switch and its ending without the backend")
    func theDemoAccountsPenPal() async throws {
        let world = World()
        let demo = DemoAccountTests.demoSignIn()

        await world.model.set(.clubs, to: true, of: Self.ming, from: Self.off, for: demo)?.value
        #expect(world.iAllow == PenPalAPI.Allows(latestClassTable: Self.off.latestClassTable, clubs: true, assignments: Self.off.assignments))
        await world.model.end(world.person, for: demo)?.value

        #expect(!world.model.showsFailed)
        #expect(world.list.people.map(\.nickname) == ["Copy"])
        #expect(SettingsAPIStub.requests(for: world.url).isEmpty)
    }

    @Test("the demo account's blocked pen pal is on its block list, newest first, until unblocked or the sign-in ends")
    func theDemoAccountsBlock() async throws {
        let world = World()
        let signIns = SignInSeries()
        signIns.startDemo()
        let demo = signIns.currentSignIn
        world.demoBlocks.add(.init(studentId: "B11300010", name: nil), for: demo)

        await world.model.end(world.person, blocking: true, for: demo)?.value

        #expect(world.list.people.map(\.nickname) == ["Copy"])
        let page = PenPalBlocks(signIn: demo, demoBlocks: world.demoBlocks)
        await page.load()
        let blocks = try #require(page.blocks)
        #expect(blocks == [.init(studentId: "B11300009", name: "王小明"), .init(studentId: "B11300010", name: nil)])
        #expect(await page.unblock(blocks[0]) == nil)
        #expect(page.blocks == [blocks[1]])
        await page.load()
        #expect(page.blocks == [blocks[1]])
        #expect(SettingsAPIStub.requests(under: world.base).isEmpty)

        signIns.end()
        #expect(world.demoBlocks.blocks.isEmpty)
    }

    @Test("whether this device is the last that shares is the backend's answer, unknown when it gave none or could not be reached, and never asked for the demo account")
    func theLastSharingDevice() async throws {
        let world = World()
        let listURL = try #require(URL(string: world.base.absoluteString + "/pen-pals"))
        for (field, expected) in [(#", "last_sharing_device": true"#, true), (#", "last_sharing_device": false"#, false), ("", nil)] as [(String, Bool?)] {
            SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(#"{"pen_pals": [], "version": "1"\#(field)}"#.utf8)), for: listURL)
            #expect(await world.changes.isLastSharingDevice(for: testSignIn) == expected, "\(field)")
        }
        SettingsAPIStub.enqueue(.noReply, for: listURL)
        #expect(await world.changes.isLastSharingDevice(for: testSignIn) == nil)
        let sent = SettingsAPIStub.requests(for: listURL)
        #expect(sent.count == 4)
        #expect(sent.allSatisfy { $0.value(forHTTPHeaderField: "If-None-Match") == nil })

        #expect(await world.changes.isLastSharingDevice(for: DemoAccountTests.demoSignIn()) == false)
        #expect(SettingsAPIStub.requests(for: listURL).count == 4)
    }

    @Test("ending takes the pen pal off the list, also when the backend no longer knows the pairing, and a failure keeps them")
    func ending() async throws {
        let failed = World()
        SettingsAPIStub.enqueue(.noReply, for: failed.url)
        await failed.model.end(failed.person, for: testSignIn)?.value
        #expect(failed.model.showsFailed && failed.model.failure == .offline)
        #expect(failed.list.people.map(\.nickname) == ["阿明", "Copy"])

        let ended = World()
        ended.answer(status: 204)
        await ended.model.end(ended.person, for: testSignIn)?.value
        #expect(!ended.model.showsFailed)
        #expect(ended.list.people.map(\.nickname) == ["Copy"])
        #expect(SettingsAPIStub.requests(for: ended.url).map(\.httpMethod) == ["DELETE"])

        let gone = World()
        gone.answer(status: 404, #"{"error": "pen_pal_not_found"}"#)
        await gone.model.end(gone.person, for: testSignIn)?.value
        #expect(!gone.model.showsFailed)
        #expect(gone.list.people.map(\.nickname) == ["Copy"])
        #expect((ended.list.penPalsETag, ended.reads.count, failed.reads.count) == (nil, 1, 0))
    }

    @Test("a block also stands when the other student had ended the pairing, and one that did not get through keeps the pen pal", arguments: [204, 503])
    func endingAndBlocking(status: Int) async throws {
        let world = World()
        let refuse = try #require(URL(string: world.base.absoluteString + "/pen-pals/requests/refuse"))
        SettingsAPIStub.enqueue(.init(statusCode: 204, body: Data()), for: try #require(URL(string: world.url.absoluteString + "?block=true")))
        SettingsAPIStub.enqueue(.init(statusCode: status, body: Data()), for: refuse)

        await world.model.end(world.person, blocking: true, for: testSignIn)?.value

        let body = try #require(SettingsAPIStub.requests(for: refuse).first.flatMap(SettingsAPIStub.bodyData))
        let sent = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(sent["student_id"] as? String == "B11300009")
        #expect(sent["block"] as? Bool == true)
        #expect(world.model.showsFailed == (status != 204))
        #expect(world.list.people.map(\.nickname) == (status == 204 ? ["Copy"] : ["阿明", "Copy"]))
    }

    @Test("a block asked about before the list dropped the pen pal still reaches the backend")
    func blockingSomeoneTheListDropped() async throws {
        let world = World()
        let refuse = try #require(URL(string: world.base.absoluteString + "/pen-pals/requests/refuse"))
        SettingsAPIStub.enqueue(.init(statusCode: 204, body: Data()), for: try #require(URL(string: world.url.absoluteString + "?block=true")))
        SettingsAPIStub.enqueue(.init(statusCode: 204, body: Data()), for: refuse)
        world.list.update(for: testSignIn) { $0 = [] }

        await world.model.end(world.person, blocking: true, for: testSignIn)?.value

        #expect(SettingsAPIStub.requests(for: refuse).count == 1)
        #expect(!world.model.showsFailed)
    }

    @Test("the page names the pen pal as the school does and shows the four switches as stored", arguments: ClubScreensTests.looks)
    func thePage(look: ClubScreensTests.Look) async throws {
        try await withAccessibilityAutomation {
            let world = World()
            let view = NavigationStack { PenPalPage(store: world.list, id: Self.ming, model: world.model) }
            let window = try ClubScreensTests.show(view, look: look)
            defer { window.isHidden = true }

            // The largest text leaves room for few of them under the picture.
            try await waitUntil { window.rootViewController?.view.descendants(ofType: UISwitch.self).isEmpty == false }
            let switches = try #require(window.rootViewController?.view.descendants(ofType: UISwitch.self))
                .sorted { $0.convert($0.bounds, to: window).minY < $1.convert($1.bounds, to: window).minY }
            #expect(switches.first?.isOn == true)
            #expect(switches.dropFirst().allSatisfy { !$0.isOn })
            for text in [
                "王小明", "B11300009", String(localized: "pen_pal_allow_section"), String(localized: "pen_pal_switch_latest"),
                String(localized: "pen_pal_switch_past"),
                String(localized: "pen_pal_switch_clubs"), String(localized: "pen_pal_switch_assignments"),
                String(localized: "pen_pal_report"),
                String(format: String(localized: "pen_pal_end_since"), world.person.penPal?.pairedAt.spokenDate ?? ""),
            ] {
                let page = try #require(window.rootViewController?.view.descendants(ofType: UICollectionView.self).first)
                while true {
                    for _ in 0..<100 where !ClubScreensTests.shows(text, in: window) { try await Task.sleep(for: .milliseconds(10)) }
                    let bottom = page.contentSize.height - page.bounds.height + page.adjustedContentInset.bottom
                    guard !ClubScreensTests.shows(text, in: window), bottom > page.contentOffset.y else { break }
                    // The largest text puts the last rows under the fold.
                    page.setContentOffset(CGPoint(x: 0, y: min(bottom, page.contentOffset.y + page.bounds.height / 2)), animated: false)
                }
                #expect(ClubScreensTests.shows(text, in: window), "\(text)")
            }
            let language = Bundle.main.preferredLocalizations.first ?? "en"
            window.saveSnapshot(as: "pen-pal-switches-\(look.testDescription)-\(language)-\(UIDevice.current.systemVersion)")

            world.answer(status: 204)
            await world.model.end(world.person, for: testSignIn)?.value
            try await waitUntil { !shownListLabels(in: window).contains { $0.contains("B11300009") } }
        }
    }

    @Test("removing a pen pal asks in an alert, as on the class table")
    func removalAsksInAnAlert() async throws {
        let world = World()
        let view = NavigationStack { PenPalPage(store: world.list, id: Self.ming, model: world.model) }
        let window = try ClubScreensTests.show(view, look: ClubScreensTests.looks[0])
        defer { window.isHidden = true }
        try await waitUntil { window.rootViewController?.view.descendants(ofType: UISwitch.self).count ?? 0 >= 3 }

        world.model.asksToEnd = true

        try await waitUntil { window.rootViewController?.presentedViewController.map { !$0.isBeingPresented } ?? false }
        let question = try #require(window.rootViewController?.presentedViewController as? UIAlertController)
        window.saveSnapshot(as: "pen-pal-remove-confirmation-\(UIDevice.current.systemVersion)")
        #expect(question.preferredStyle == .alert)

        world.model.asksToEnd = false
        try await waitUntil { window.rootViewController?.presentedViewController == nil }
    }
}
#endif
