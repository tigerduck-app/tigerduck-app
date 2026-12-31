import Defaults
import Foundation
import Testing
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct PenPalLinkModelTests {
    private static func own(_ code: Character) -> String {
        #"{"code": "x", "link": "\#(link(code))", "student": {"student_id": "B11300000", "name": "陳怡君", "moodle_user_id": 42}}"#
    }

    private static func link(_ code: Character) -> String { "HTTPS://SHARE.TIGERDUCK.APP/PENPAL/" + String(repeating: code, count: 26) }

    @MainActor
    private final class World {
        let base = SettingsAPIStub.uniqueBaseURL()
        var blocked: PenPalPairingFailure?
        private(set) var pairing = PenPalPairingWorld()

        init() {
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [SettingsAPIStub.self]
            let base = base
            pairing = PenPalPairingWorld(
                client: PenPalClient(baseURL: { base }, session: URLSession(configuration: config), auth: .signedIn { "Bearer session" }),
                refresh: { _ in }, blocked: { [weak self] _ in self?.blocked }, resets: PenPalLinkResets()
            )
        }

        func url(_ path: String) -> URL { URL(string: base.absoluteString + "/pen-pals/link" + path)! }

        func answer(_ path: String, status: Int = 200, _ json: String, gate: SettingsAPIStub.ReplyGate? = nil) {
            SettingsAPIStub.enqueue(.init(statusCode: status, body: Data(json.utf8), gate: gate), for: url(path))
        }

        func model() -> PenPalLinkModel { PenPalLinkModel(signIn: testSignIn, studentId: "B11300000", world: pairing) }
    }

    private static func withNoKeptLink(_ body: (World) async throws -> Void) async throws {
        try await withExclusiveRealDefaults {
            Defaults.reset(.penPalLink)
            defer { Defaults.reset(.penPalLink) }
            try await body(World())
        }
    }

    @Test("the link is kept, so the next page shows it at once and without a connection")
    func theLinkIsKept() async throws {
        try await Self.withNoKeptLink { world in
            world.answer("", Self.own("A"))
            let model = world.model()
            #expect(model.link == nil)
            #expect(model.owner?.label == "B11300000")
            await model.load()
            #expect(model.link == Self.link("A"))
            #expect(model.owner?.label == "陳怡君 B11300000")
            #expect(model.linkToPaste.flatMap(PenPalLink.code) == String(repeating: "A", count: 26))

            let next = world.model()
            #expect(next.link == Self.link("A"))
            SettingsAPIStub.enqueue(.noReply, for: world.url(""))
            await next.load()
            #expect(next.link == Self.link("A"))
            #expect(next.failure == nil)
        }
    }

    @Test("a reset replaces the link, and a read that began before it cannot bring the old one back")
    func aReset() async throws {
        try await Self.withNoKeptLink { world in
            let gate = SettingsAPIStub.ReplyGate()
            world.answer("", Self.own("A"), gate: gate)
            let model = world.model()
            let read = Task { await model.load() }
            try await waitUntil { SettingsAPIStub.requests(for: world.url("")).count == 1 }

            world.answer("/reset", Self.own("B"))
            #expect(await world.model().reset() == nil)
            world.answer("", Self.own("B"))
            gate.open()
            await read.value

            #expect(model.link == Self.link("B"))
            #expect(world.model().link == Self.link("B"))
        }
    }

    @Test("a page opened while the menu resets the link shows the new one, and a second reset joins the first")
    func duringAReset() async throws {
        try await Self.withNoKeptLink { world in
            let gate = SettingsAPIStub.ReplyGate()
            world.answer("/reset", Self.own("B"), gate: gate)
            let menu = Task { await world.model().reset() }
            try await waitUntil { SettingsAPIStub.requests(for: world.url("/reset")).count == 1 }

            let page = world.model()
            world.answer("", Self.own("B"))
            let read = Task { await page.load() }
            let again = Task { await page.reset() }
            try await waitUntil { page.isResetting }
            #expect(SettingsAPIStub.requests(for: world.url("")).isEmpty)
            gate.open()

            #expect(await menu.value == nil)
            #expect(await again.value == nil)
            await read.value
            #expect(page.link == Self.link("B"))
            #expect(SettingsAPIStub.requests(for: world.url("/reset")).count == 1)
        }
    }

    @Test("a page opened while the menu resets the link drops the old one once it is reset, also when it cannot read the new one")
    func offlineAfterAReset() async throws {
        try await Self.withNoKeptLink { world in
            world.answer("", Self.own("A"))
            await world.model().load()
            let gate = SettingsAPIStub.ReplyGate()
            world.answer("/reset", Self.own("B"), gate: gate)
            let menu = Task { await world.model().reset() }
            try await waitUntil { SettingsAPIStub.requests(for: world.url("/reset")).count == 1 }

            let page = world.model()
            #expect(page.link == Self.link("A"))
            SettingsAPIStub.enqueue(.noReply, for: world.url(""))
            let read = Task { await page.load() }
            await Task.yield()
            gate.open()
            _ = await menu.value
            await read.value

            #expect(page.link == Self.link("B"))
        }
    }

    @Test("a reset that fails says why and leaves the link")
    func aFailedReset() async throws {
        try await Self.withNoKeptLink { world in
            world.answer("", Self.own("A"))
            let model = world.model()
            await model.load()
            world.answer("/reset", status: 409, #"{"error": "suspended"}"#)
            #expect(await model.reset() == .suspended)
            #expect(model.link == Self.link("A"))
        }
    }

    @Test("a device that cannot pair asks for nothing, and a refusal of the backend takes the link away")
    func noLink() async throws {
        try await Self.withNoKeptLink { world in
            world.blocked = .needsSync
            let model = world.model()
            await model.load()
            #expect(model.failure == .needsSync)
            #expect(await model.reset() == .needsSync)
            #expect(SettingsAPIStub.requests(under: world.base).isEmpty)

            world.blocked = nil
            world.answer("", Self.own("A"))
            await model.load()
            #expect((model.link, model.failure) == (Self.link("A"), nil))
            world.answer("", status: 409, #"{"error": "suspended"}"#)
            await model.load()
            #expect((model.link, model.failure) == (nil, .suspended))
        }
    }
}
