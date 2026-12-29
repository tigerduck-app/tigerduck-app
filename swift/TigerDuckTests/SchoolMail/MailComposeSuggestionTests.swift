#if os(iOS)
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

extension MailComposeViewModelTests {
    typealias Fixture = MailRecipientSuggestionsTests

    static func suggestionCache() -> MailCache {
        let cache = SchoolMailTestDoubles.temporaryCache()
        cache.savePage(Fixture.page([
            Fixture.mail(from: Fixture.me, to: ["陳怡君 <yichun@mail.example.edu.tw>"], uid: 1),
            Fixture.mail(from: Fixture.me, to: ["陳柏翰 <phchen@mail.example.edu.tw>"], daysAgo: 3, uid: 2),
        ], in: Self.sent))
        cache.savePage(Fixture.page([
            Fixture.mail(from: "cmchen@mail.example.edu.tw", name: "陳志明老師", uid: 1),
            Fixture.mail(from: "cs-ta@mail.example.edu.tw", name: "資工系 陳助教", daysAgo: 2, uid: 2),
            Fixture.mail(from: "lin@mail.example.edu.tw", name: "林小美", uid: 3),
        ]))
        return cache
    }

    static func suggestingModel(account: AccountSession = AccountSession(), cache: MailCache) -> MailComposeViewModel {
        MailComposeViewModel(
            context: MailComposeContext(mode: .new),
            session: MailPageSession(idleClose: .milliseconds(10), open: { RefusingMailClient() }, account: account),
            sender: MailAddress(name: nil, address: Fixture.me),
            folderRoles: [.inbox: "INBOX", .sent: Self.sent, .drafts: Self.drafts],
            prefs: InMemoryMailPreferences(),
            cache: cache,
            sleep: { _ in },
            now: { Fixture.now }
        )
    }

    static let suggested = ["yichun", "phchen", "cmchen", "cs-ta"].map { "\($0)@mail.example.edu.tw" }

    @Test func theRecipientFieldsSuggestThePeopleInTheCachedMailButNotOnesAlreadyAddressed() async {
        let model = Self.suggestingModel(cache: Self.suggestionCache())
        await model.contacts.load()
        #expect(model.recipientSuggestions(for: "陳").map(\.address) == Self.suggested)
        #expect(model.recipientSuggestions(for: "林").map(\.name) == ["林小美"])

        model.cc = "陳怡君 <YiChun@mail.example.edu.tw>, 陳"
        #expect(model.recipientSuggestions(for: "陳").map(\.address) == Array(Self.suggested.dropFirst()))
    }

    @Test func aFullyTypedAddressStillSuggestsItsPersonUnlessAnotherFieldHasThem() async {
        let model = Self.suggestingModel(cache: Self.suggestionCache())
        await model.contacts.load()
        let typed = "yichun@mail.example.edu.tw"
        model.to = typed
        #expect(model.recipientSuggestions(for: typed).map(\.name) == ["陳怡君"])

        model.cc = "陳怡君 <yichun@mail.example.edu.tw>"
        #expect(model.recipientSuggestions(for: typed).isEmpty)
    }

    @Test func aSignOutTakesTheSuggestionsAwayAndTheNextScreenFindsNone() async {
        let account = AccountSession()
        let cache = Self.suggestionCache()
        let model = Self.suggestingModel(account: account, cache: cache)
        await model.contacts.load()
        #expect(!model.recipientSuggestions(for: "陳").isEmpty)

        account.endSignIn()
        cache.clearAll()
        #expect(model.recipientSuggestions(for: "陳").isEmpty)
        let next = Self.suggestingModel(account: account, cache: cache)
        await next.contacts.load()
        #expect(next.recipientSuggestions(for: "陳").isEmpty)
    }

    @Test func aComposerThatClosesBeforeTheSuggestionsLoadKeepsNone() async {
        let model = Self.suggestingModel(cache: Self.suggestionCache())
        let load = Task { await model.contacts.load() }
        load.cancel()
        await load.value
        #expect(model.recipientSuggestions(for: "陳").isEmpty)
    }

    @Test func readingTheCachedPagesStopsOnceItsTaskIsCancelled() async {
        let cache = Self.suggestionCache()
        let pages = await Task.detached { () -> [MailFolderPage] in
            withUnsafeCurrentTask { $0?.cancel() }
            return cache.loadPages()
        }.value
        #expect(pages.isEmpty)
        #expect(cache.loadPages().count == 2)
    }
}

@MainActor
@Suite(.serialized)
struct MailComposeSuggestionScreenTests {
    static let language = Bundle.main.preferredLocalizations.first ?? "en"

    static func rows(in window: UIWindow) -> [NSObject] {
        var seen = Set<String>()
        return exposedAccessibilityElements(in: window).filter {
            let label = $0.accessibilityLabel ?? ""
            return label.contains("@mail.example.edu.tw") && !label.contains("<") && seen.insert(label).inserted
        }
    }

    @Test("typing in To lists the matches under it, each read name then address, and a pick becomes a recipient",
          arguments: ClubScreensTests.looks)
    func suggestAndPick(look: ClubScreensTests.Look) async throws {
        try await withAccessibilityAutomation {
            let model = MailComposeViewModelTests.suggestingModel(cache: MailComposeViewModelTests.suggestionCache())
            let window = try ClubScreensTests.show(MailComposeView(viewModel: model), look: look,
                                                   height: look.textSize == .large ? 812 : 1600)
            defer { window.isHidden = true }
            try await waitUntil { !window.descendants(ofType: UITextField.self).isEmpty }
            let field = try #require(window.descendants(ofType: UITextField.self).first)
            field.becomeFirstResponder()
            try await waitUntil { field.isFirstResponder }
            field.insertText("陳")

            let names = ["陳怡君", "陳柏翰", "陳志明老師", "資工系 陳助教"]
            try await waitUntil { Self.rows(in: window).count == names.count }
            let rows = Self.rows(in: window)
            for (row, (name, address)) in zip(rows, zip(names, MailComposeViewModelTests.suggested)) {
                let label = row.accessibilityLabel ?? ""
                #expect(label.hasPrefix(name) && label.hasSuffix(address), "\(label)")
            }
            #expect(accessibilityElement(labeled: String(localized: "a11y_school_mail_recipient_suggestions"), in: window) != nil)
            window.saveSnapshot(as: "mail-suggest-\(look.testDescription)-\(Self.language)")

            _ = rows.first?.accessibilityActivate()
            try await waitUntil { model.to == "陳怡君 <yichun@mail.example.edu.tw>" }
            try await waitUntil { Self.rows(in: window).isEmpty }
            #expect(accessibilityElement(labeled: "陳怡君 <yichun@mail.example.edu.tw>", in: window) != nil)
            #expect(window.descendants(ofType: UITextField.self).first?.isFirstResponder == true)
            window.saveSnapshot(as: "mail-picked-\(look.testDescription)-\(Self.language)")
        }
    }

    private static func name(_ keys: String.LocalizationValue...) -> String {
        keys.map { String(localized: $0) }.joined(separator: "/")
    }

    private static func title(_ name: String, in window: UIWindow) -> CGRect? {
        accessibilityElement(labeled: String(format: String(localized: "school_mail_field_label"), name), in: window)?.accessibilityFrame
    }

    /// SwiftUI labels its text fields only when the accessibility tree is read.
    private static func field(_ name: String, in window: UIWindow) -> UITextField? {
        guard exposedAccessibilityLabels(in: window).contains(name) else { return nil }
        return window.descendants(ofType: UITextField.self).first { $0.accessibilityLabel == name }
    }

    private static func contactButton(in window: UIWindow) -> CGRect? {
        exposedAccessibilityElements(in: window)
            .first { $0.accessibilityLabel == String(localized: "school_mail_add_contact") }?.accessibilityFrame
    }

    @Test("a row's title keeps its place whichever row is written in", arguments: ClubScreensTests.looks)
    func titlesStayPut(look: ClubScreensTests.Look) async throws {
        try await withAccessibilityAutomation {
            let model = MailComposeViewModelTests.suggestingModel(cache: SchoolMailTestDoubles.temporaryCache())
            (model.to, model.cc, model.showCcBcc) = ("陳怡君 <yichun@mail.example.edu.tw>", "phchen@mail.example.edu.tw", true)
            let window = try ClubScreensTests.show(MailComposeView(viewModel: model), look: look, height: 1600)
            defer { window.isHidden = true }
            let names = [Self.name("school_mail_to"), Self.name("school_mail_cc"), Self.name("school_mail_bcc"), Self.name("school_mail_subject")]
            // iOS 18 scrolls to the row written in, so each title is measured from the first one.
            @MainActor func titles() -> [CGFloat] {
                let tops = names.compactMap { Self.title($0, in: window)?.minY }
                return tops.map { $0 - (tops.first ?? 0) }
            }
            try await waitUntil { titles().count == names.count && Self.contactButton(in: window) == nil }
            let atRest = titles()
            if look.textSize == .large { #expect(zip(atRest, atRest.dropFirst()).allSatisfy { abs($1 - $0 - 48) < 0.5 }, "\(atRest)") }

            for (index, name) in names.enumerated() {
                let field = try #require(Self.field(name, in: window))
                field.becomeFirstResponder()
                try await waitUntil {
                    let button = Self.contactButton(in: window)
                    guard field.isFirstResponder, name != names.last else { return field.isFirstResponder && button == nil }
                    let top = (Self.title(names[0], in: window)?.minY ?? 0)
                    return button.map { atRest[index] < $0.midY - top && $0.midY - top < atRest[index + 1] } ?? false
                }
                // The largest text field grows by a point the first time it is written in.
                #expect(zip(titles(), atRest).allSatisfy { abs($0 - $1) < (look.textSize == .large ? 0.1 : 1.1) }, "\(titles()) \(atRest)")
            }
        }
    }

    @Test("Cc and Bcc fold into one row again once both are empty and another row is written in")
    func emptyCopiesFold() async throws {
        try await withAccessibilityAutomation {
            let model = MailComposeViewModelTests.suggestingModel(cache: SchoolMailTestDoubles.temporaryCache())
            let window = try ClubScreensTests.show(MailComposeView(viewModel: model), look: ClubScreensTests.looks[0], height: 812)
            defer { window.isHidden = true }
            let (folded, cc, bcc) = (Self.name("school_mail_cc", "school_mail_bcc"), Self.name("school_mail_cc"), Self.name("school_mail_bcc"))
            @MainActor func write(in name: String) async throws {
                try await waitUntil { Self.field(name, in: window) != nil }
                let field = try #require(Self.field(name, in: window))
                field.becomeFirstResponder()
                try await waitUntil { field.isFirstResponder }
            }

            try await waitUntil { Self.field(Self.name("school_mail_to"), in: window)?.isFirstResponder == true }
            for other in [Self.name("school_mail_subject"), Self.name("school_mail_to")] {
                try await write(in: folded)
                try await waitUntil { Self.field(bcc, in: window) != nil }
                try await waitUntil { Self.field(cc, in: window)?.isFirstResponder == true }
                try await write(in: bcc)
                Self.field(bcc, in: window)?.resignFirstResponder()
                try await waitUntil { Self.contactButton(in: window) == nil }
                #expect(model.showCcBcc)
                try await write(in: other)
                try await waitUntil { Self.field(folded, in: window) != nil && Self.field(bcc, in: window) == nil }
            }

            try await write(in: folded)
            try await waitUntil { Self.field(cc, in: window)?.isFirstResponder == true }
            Self.field(cc, in: window)?.insertText("yichun")
            try await waitUntil { model.cc == "yichun" }
            try await write(in: Self.name("school_mail_subject"))
            try await waitUntil { Self.contactButton(in: window) == nil }
            #expect(model.showCcBcc)
            #expect(model.cc == "yichun")
        }
    }
}
#endif
