#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct PenPalCodeSheetTests {
    private static let code = "7K2M9XQ4T8RWN6C3HVPJ5YDA0B"
    private static let link = "HTTPS://SHARE.TIGERDUCK.APP/PENPAL/\(code)"

    private static func model(refusedFirst: Bool = false) -> (PenPalCodeModel, URL) {
        let base = SettingsAPIStub.uniqueBaseURL()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        var world = PenPalPairingWorld()
        world.client = PenPalClient(baseURL: { base }, session: URLSession(configuration: config), auth: .signedIn { "Bearer session" })
        world.refresh = { _ in }
        world.blocked = { _ in nil }
        let id = UUID()
        let codes = URL(string: base.absoluteString + "/pen-pals/codes")!
        let expires = ISO8601DateFormatter().string(from: Date().addingTimeInterval(598))
        if refusedFirst {
            SettingsAPIStub.enqueue(.init(statusCode: 429, body: Data(#"{"error": "too_many_pen_pal_codes", "message": ""}"#.utf8)), for: codes)
        }
        SettingsAPIStub.enqueue(.init(statusCode: 201, body: Data(#"""
        {"id": "\#(id.uuidString.lowercased())", "code": "\#(code)", "link": "\#(link)", "expires_at": "\#(expires)"}
        """#.utf8)), for: codes)
        SettingsAPIStub.enqueue(
            .init(statusCode: 200, body: Data(#"{"student": {"student_id": "B11300000", "name": "王小明"}}"#.utf8)),
            for: codes.appending(path: "inviter")
        )
        return (PenPalCodeModel(signIn: testSignIn, studentId: "B11300000", world: world), codes.appending(path: id.uuidString.lowercased()))
    }

    private struct Presented: View {
        let model: PenPalCodeModel
        let session: AccountSession
        @State private var shown: PenPalCodeModel?

        var body: some View {
            Color.clear
                .penPalCodeSheet(model: $shown, signIn: session.currentSignIn)
                .onAppear { shown = model }
        }
    }

    @Test("on a small phone the opening sheet shows the whole code, which reads back as the link with the icon over it, who it is from and the time left, and closing takes the code back", arguments: ClubScreensTests.looks)
    func theSheetOnASmallPhone(look: ClubScreensTests.Look) async throws {
        try await withAccessibilityAutomation {
            let (model, own) = Self.model()
            let session = AccountSession()
            let window = try ClubScreensTests.show(Presented(model: model, session: session), look: look, width: 375, height: 667)
            defer { window.isHidden = true }
            let host = try #require(window.rootViewController)

            try await waitUntil { host.presentedViewController.map { !$0.isBeingPresented } ?? false }
            let presented = try #require(host.presentedViewController)
            var read: CIQRCodeFeature?
            try await waitUntil {
                let format = UIGraphicsImageRendererFormat()
                format.scale = 2
                let shot = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
                    window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
                }.cgImage
                read = shot.flatMap { ClassTableShareQRCodeTests.scan($0, enlargedBy: 1) }
                return read != nil
            }
            let feature = try #require(read)
            #expect(feature.messageString == Self.link)
            let visible = presented.view.convert(presented.view.bounds, to: window).intersection(window.bounds)
            let symbol = CGRect(
                x: feature.bounds.minX / 2, y: window.bounds.height - feature.bounds.maxY / 2,
                width: feature.bounds.width / 2, height: feature.bounds.height / 2
            )
            #expect(visible.contains(symbol))
            #expect(abs(presented.view.bounds.height - 460) < 1)
            try await waitUntil { accessibilityElement(labeled: "王小明 B11300000", in: presented.view) != nil }
            #expect(accessibilityElement(labeled: String(localized: "a11y_pen_pal_code_qr"), in: presented.view) != nil)
            window.saveSnapshot(as: "pen-pal-code-\(look.testDescription)-\(UIDevice.current.systemVersion)")

            SettingsAPIStub.enqueue(.init(statusCode: 204, body: Data()), for: own)
            host.dismiss(animated: false)
            try await waitUntil { SettingsAPIStub.requests(for: own).contains { $0.httpMethod == "DELETE" } }
        }
    }

    @Test("the copied link has its scheme and host in lower case, as chat apps make no link of HTTPS://, and still names the code")
    func theCopiedLink() async throws {
        try await withAccessibilityAutomation {
            let (model, own) = Self.model()
            let session = AccountSession()
            let window = try ClubScreensTests.show(Presented(model: model, session: session), look: ClubScreensTests.looks[0])
            defer { window.isHidden = true }
            let host = try #require(window.rootViewController)
            UIPasteboard.general.string = "before"

            try await waitUntil { model.code != nil && host.presentedViewController.map { !$0.isBeingPresented } ?? false }
            let sheet = try #require(host.presentedViewController)
            let label = String(localized: "class_table_share_copy_link")
            // UIKit's bar button takes no accessibility activation here, only its control event.
            let copy = { sheet.view.descendants(ofType: UIControl.self).first { $0.accessibilityLabel == label && $0.isEnabled } }
            try await waitUntil { copy() != nil }
            try #require(copy()).sendActions(for: .touchUpInside)
            try await waitUntil { UIPasteboard.general.string != "before" }

            let copied = try #require(UIPasteboard.general.string)
            #expect(copied == "https://share.tigerduck.app/PENPAL/\(Self.code)")
            #expect(PenPalLink.code(in: copied) == Self.code)

            SettingsAPIStub.enqueue(.init(statusCode: 204, body: Data()), for: own)
            host.dismiss(animated: false)
            try await waitUntil { SettingsAPIStub.requests(for: own).contains { $0.httpMethod == "DELETE" } }
        }
    }

    @Test("a code refused for too many tries says so in the sheet, which gets one by itself later")
    func aRefusedCodeComesLater() async throws {
        try await withAccessibilityAutomation {
            let (model, own) = Self.model(refusedFirst: true)
            let session = AccountSession()
            let window = try ClubScreensTests.show(Presented(model: model, session: session), look: ClubScreensTests.looks[0])
            defer { window.isHidden = true }
            let host = try #require(window.rootViewController)
            @MainActor func shows(_ label: String) -> Bool {
                host.presentedViewController.map { accessibilityElement(labeled: label, in: $0.view) != nil } ?? false
            }

            try await waitUntil { shows(String(localized: "pen_pal_code_too_many")) }
            #expect(!(host.presentedViewController?.presentedViewController is UIAlertController))
            window.saveSnapshot(as: "pen-pal-code-too-many-\(UIDevice.current.systemVersion)")
            try await waitUntil { shows(String(localized: "a11y_pen_pal_code_qr")) }

            SettingsAPIStub.enqueue(.init(statusCode: 204, body: Data()), for: own)
            host.dismiss(animated: false)
            try await waitUntil { SettingsAPIStub.requests(for: own).contains { $0.httpMethod == "DELETE" } }
        }
    }

    @Test("a sign-out closes the sheet")
    func aSignOutClosesTheSheet() async throws {
        let (model, own) = Self.model()
        let session = AccountSession()
        let window = try ClubScreensTests.show(Presented(model: model, session: session), look: ClubScreensTests.looks[0])
        defer { window.isHidden = true }
        let host = try #require(window.rootViewController)
        try await waitUntil { host.presentedViewController.map { !$0.isBeingPresented } ?? false }
        SettingsAPIStub.enqueue(.init(statusCode: 204, body: Data()), for: own)

        session.endSignIn()

        try await waitUntil { host.presentedViewController == nil }
    }

    @MainActor
    @Observable
    final class Prompted {
        var prompt: PenPalPrompt?
        var answers: [PenPalPrompt.Answer] = []
    }

    struct Prompts: View {
        let prompted: Prompted

        var body: some View {
            Color.clear.penPalPrompts(prompted.prompt) { prompted.answers.append($0) }
        }
    }

    private static let ming = PenPalStudent(name: "王小明", studentId: "B11300009")

    @Test("each step of pairing is one alert with its own words and buttons", arguments: [
        (PenPalPrompt.confirm(ming), "pen_pal_add_title", "王小明 B11300009", ["action_cancel", "pen_pal_accept"]),
        (.waiting(ming), "pen_pal_waiting_title", "王小明 B11300009", ["action_cancel"]),
        (.asked(ming), "pen_pal_request_title", "王小明 B11300009", ["pen_pal_refuse", "pen_pal_accept"]),
        (.paired(PairedPenPal(id: UUID(), student: ming)), "pen_pal_added_title", String(localized: "pen_pal_added_message"), ["action_done"]),
        (.failed(.refused), "pen_pal_refused", nil, ["action_got_it"]),
        (.failed(.codeGone), "pen_pal_code_gone", nil, ["action_got_it"]),
        (.failed(.needsSync), "pen_pal_needs_sync", nil, ["action_cancel", "action_go_to_settings"]),
        (.failed(.otherSyncOff), "pen_pal_other_sync_off", nil, ["action_got_it"]),
        (.failed(.already), "pen_pal_already", nil, ["action_got_it"]),
        (.failed(.limit), "pen_pal_limit", nil, ["action_got_it"]),
        (.failed(.demo), "pen_pal_unavailable_demo", nil, ["action_got_it"]),
        (.failed(.tooManyTries), "pen_pal_code_too_many", nil, ["action_got_it"]),
        (.failed(.unreachable), "error_network_unavailable", nil, ["action_got_it"]),
    ] as [(PenPalPrompt, String, String?, [String])])
    func thePrompts(prompt: PenPalPrompt, title: String, message: String?, buttons: [String]) async throws {
        let prompted = Prompted()
        let window = try ClubScreensTests.show(Prompts(prompted: prompted), look: ClubScreensTests.looks[0])
        defer { window.isHidden = true }
        func words(_ key: String) -> String { Bundle.main.localizedString(forKey: key, value: nil, table: nil) }

        prompted.prompt = prompt

        try await waitUntil { window.rootViewController?.presentedViewController is UIAlertController }
        let alert = try #require(window.rootViewController?.presentedViewController as? UIAlertController)
        #expect(alert.title == words(title))
        #expect(alert.message == message)
        #expect(Set(alert.actions.compactMap(\.title)) == Set(buttons.map(words)))
        if case .paired = prompt {
            #expect(alert.textFields?.first?.placeholder == "王小明")
        } else {
            #expect(alert.textFields?.isEmpty ?? true)
        }
        window.rootViewController?.dismiss(animated: false)
    }

    @Test("a step that follows another closes the first alert and shows its own")
    func oneAlertAfterAnother() async throws {
        let prompted = Prompted()
        let window = try ClubScreensTests.show(Prompts(prompted: prompted), look: ClubScreensTests.looks[0])
        defer { window.isHidden = true }
        func title() -> String? { (window.rootViewController?.presentedViewController as? UIAlertController)?.title }

        func buttons() -> [String] { (window.rootViewController?.presentedViewController as? UIAlertController)?.actions.compactMap(\.title) ?? [] }

        prompted.prompt = .waiting(Self.ming)
        try await waitUntil { title() == String(localized: "pen_pal_waiting_title") }
        prompted.prompt = .paired(PairedPenPal(id: UUID(), student: Self.ming))
        try await waitUntil { title() == String(localized: "pen_pal_added_title") }
        #expect(buttons() == [String(localized: "action_done")])
        prompted.prompt = .failed(.codeGone)
        try await waitUntil { title() == String(localized: "pen_pal_code_gone") }
        #expect(buttons() == [String(localized: "action_got_it")])
        prompted.prompt = nil
        try await waitUntil { window.rootViewController?.presentedViewController == nil }
    }

    @Test("a scanned pairing link asks the backend whose it is, and a link opened over the wait takes the request back and shows its own once the alert has gone")
    func theImportReadsAPairingLink() async throws {
        let base = SettingsAPIStub.uniqueBaseURL()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SettingsAPIStub.self]
        var world = PenPalPairingWorld()
        world.client = PenPalClient(baseURL: { base }, session: URLSession(configuration: config), auth: .signedIn { "Bearer session" })
        world.refresh = { _ in }
        world.blocked = { _ in nil }
        let look = URL(string: base.absoluteString + "/pen-pals/codes/look")!
        let state = #"{"status": "waiting", "expires_at": "2026-12-09T01:55:00+00:00", "student": {"student_id": "B11300009", "name": "王小明"}, "pen_pal": null}"#
        SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(state.utf8)), for: look)
        let folder = FileManager.default.temporaryDirectory.appending(path: "PenPalCodeSheetTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = ClassTableImportModel(
            store: ImportedClassTableStore(fileURL: folder.appending(path: "imported.json"), signedInStudentId: { "B11300000" }),
            signedInStudentId: { "B11300000" }, signIn: testSignIn, lookup: { _, _ in [] }, pairing: PenPalRequest(world: world)
        )

        #expect(model.scanned("https://share.tigerduck.app/penpal/\(Self.code.lowercased())?openExternalBrowser=1"))
        try await waitUntil { model.pairing.step == .confirm(Self.ming) }
        #expect(!model.isIdle)
        #expect(model.prompt == nil)
        #expect(!model.scanned(Self.link))

        SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(state.replacingOccurrences(of: "waiting", with: "asked").utf8)), for: URL(string: base.absoluteString + "/pen-pals/codes/ask")!)
        await model.pairing.invite()
        #expect(model.pairing.step == .waiting(Self.ming))
        let withdraw = URL(string: base.absoluteString + "/pen-pals/codes/withdraw")!
        SettingsAPIStub.enqueue(.init(statusCode: 204, body: Data()), for: withdraw)
        SettingsAPIStub.enqueue(.init(statusCode: 200, body: Data(state.utf8)), for: look)
        model.linkOpened(Self.link)
        #expect(model.pairing.step == nil)
        #expect(!model.isIdle)
        await model.linkTask?.value
        try await waitUntil { model.pairing.step == .confirm(Self.ming) }
        try await waitUntil { SettingsAPIStub.requests(for: withdraw).count == 1 }

        model.cancel()
        #expect(model.isIdle)
        #expect(ShareCodeReading(Self.link) == .pairing(Self.code))
        #expect(ShareCodeReading(" share.tigerduck.app/penpal/\(Self.code.lowercased())/\n") == .pairing(Self.code))
        #expect(ShareCodeReading("HTTPS://SHARE.TIGERDUCK.APP/PENPAL/SHORT") == .invalid)
        #expect(ShareCodeReading("HTTPS://SHARE.TIGERDUCK.APP/NEWER/SHORT") == .needsUpdate)
        #expect(ClassTableImportModel.Prompt.noPairing.title == String(localized: "pen_pal_unavailable_mac"))
        #expect(ClassTableImportModel.Prompt.noPairing.message == nil)
    }
}
#endif
