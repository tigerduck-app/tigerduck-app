#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
struct ModalClosingTests {
    @Observable
    final class Sheets {
        var course = false
        var files = false
        var filesRefuseToClose = false
        var filesKept = false
        var draft = false
        var whatsNew = false
        var conflict = false
        var courseDismissals = 0
    }

    private struct Host: View {
        @Bindable var sheets: Sheets

        var body: some View {
            Color.clear
                .sheet(isPresented: $sheets.course, onDismiss: { sheets.courseDismissals += 1 }) {
                    Text("Course").sheet(isPresented: $sheets.files) {
                        Text("Files")
                            .interactiveDismissDisabled(sheets.filesRefuseToClose)
                            .keptOverReminders(sheets.filesKept)
                    }
                }
                .background(Color.clear.sheet(isPresented: $sheets.draft) {
                    Text("Draft").interactiveDismissDisabled()
                })
                .background(Color.clear.sheet(isPresented: $sheets.whatsNew) {
                    Text("What's New").whatsNewSheetPresentation()
                })
                .alert("Conflict", isPresented: $sheets.conflict) { Button("Keep") {} }
        }
    }

    private struct AtThen: Equatable {
        let closedAll: Bool
        let isPresenting: Bool
        let course: Bool
        let files: Bool
        let courseDismissals: Int
    }

    private static func show(_ sheets: Sheets, host: HostWindow = HostWindow()) throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
        window.rootViewController = UIHostingController(rootView: Host(sheets: sheets).readsHostWindow(into: host))
        window.makeKeyAndVisible()
        return window
    }

    private static func close(_ root: UIViewController, _ sheets: Sheets) async -> AtThen {
        await withCheckedContinuation { done in
            root.closePresentations { closedAll in
                done.resume(returning: AtThen(
                    closedAll: closedAll, isPresenting: root.presentedViewController != nil, course: sheets.course,
                    files: sheets.files, courseDismissals: sheets.courseDismissals
                ))
            }
        }
    }

    @Test("a sheet and the one over it close, their state cleared, before the page is pushed")
    func sheetsClose() async throws {
        let sheets = Sheets()
        let window = try Self.show(sheets)
        defer { window.isHidden = true }
        let root = try #require(window.rootViewController)
        sheets.course = true
        try await waitUntil { root.presentedViewController != nil }
        sheets.files = true
        try await waitUntil { root.presentedViewController?.presentedViewController != nil }

        #expect(await Self.close(root, sheets)
            == AtThen(closedAll: true, isPresenting: false, course: false, files: false, courseDismissals: 1))

        sheets.course = true
        try await waitUntil { root.presentedViewController != nil }
        sheets.course = false
        try await waitUntil { root.presentedViewController == nil }
    }

    @Test("an alert or a sheet that refuses a swipe down stays, and the page is pushed behind it at once")
    func guardedStays() async throws {
        let sheets = Sheets()
        let window = try Self.show(sheets)
        defer { window.isHidden = true }
        let root = try #require(window.rootViewController)

        sheets.draft = true
        try await waitUntil { root.presentedViewController != nil }
        #expect(await Self.close(root, sheets).closedAll == false)
        #expect(root.presentedViewController != nil)
        #expect(sheets.draft)
        sheets.draft = false
        try await waitUntil { root.presentedViewController == nil }

        sheets.conflict = true
        try await waitUntil { root.presentedViewController is UIAlertController }
        #expect(await Self.close(root, sheets).closedAll == false)
        #expect(root.presentedViewController != nil)
        #expect(sheets.conflict)
        sheets.conflict = false
        try await waitUntil { root.presentedViewController == nil }
    }

    @Test("a second link hears that the sheets are gone, also when they are already closing")
    func closingTwice() async throws {
        let sheets = Sheets()
        let window = try Self.show(sheets)
        defer { window.isHidden = true }
        let root = try #require(window.rootViewController)
        sheets.course = true
        try await waitUntil { root.presentedViewController.map { !$0.isBeingPresented } == true }

        var told: [Bool] = []
        root.closePresentations { told.append($0) }
        root.closePresentations { told.append($0) }
        try await Task.sleep(for: .milliseconds(100))
        root.closePresentations { told.append($0) }
        try await waitUntil { root.presentedViewController == nil }
        try? await waitUntil(timeout: .seconds(3)) { told.count == 3 }
        #expect(told == [true, true, true])
    }

    @Test("with nothing up the page is pushed at once")
    func nothingUp() async throws {
        let sheets = Sheets()
        let window = try Self.show(sheets)
        defer { window.isHidden = true }
        let root = try #require(window.rootViewController)

        #expect(await Self.close(root, sheets)
            == AtThen(closedAll: true, isPresenting: false, course: false, files: false, courseDismissals: 0))
    }

    @Test("a sheet that refuses a swipe over another keeps both up, and says so")
    func guardedOverAnother() async throws {
        let sheets = Sheets()
        let window = try Self.show(sheets)
        defer { window.isHidden = true }
        let root = try #require(window.rootViewController)
        sheets.filesRefuseToClose = true
        sheets.course = true
        try await waitUntil { root.presentedViewController != nil }
        sheets.files = true
        try await waitUntil { root.presentedViewController?.presentedViewController != nil }

        #expect(await Self.close(root, sheets)
            == AtThen(closedAll: false, isPresenting: true, course: true, files: true, courseDismissals: 0))

        sheets.course = false
        try await waitUntil { root.presentedViewController == nil }
    }

    @Test("a sheet kept over reminders stays, with the one under it, yet still closes on a swipe")
    func keptStays() async throws {
        let sheets = Sheets()
        let window = try Self.show(sheets)
        defer { window.isHidden = true }
        let root = try #require(window.rootViewController)
        sheets.filesKept = true
        sheets.course = true
        try await waitUntil { root.presentedViewController != nil }
        sheets.files = true
        try await waitUntil { root.presentedViewController?.presentedViewController.map { !$0.isBeingPresented } == true }

        #expect(root.presentedViewController?.presentedViewController?.isModalInPresentation == false)
        #expect(await Self.close(root, sheets)
            == AtThen(closedAll: false, isPresenting: true, course: true, files: true, courseDismissals: 0))

        sheets.course = false
        try await waitUntil { root.presentedViewController == nil }
    }

    @Test("What's New stays up for a reminder, also one tapped while it still slides up")
    func whatsNewStays() async throws {
        let sheets = Sheets()
        let window = try Self.show(sheets)
        defer { window.isHidden = true }
        let root = try #require(window.rootViewController)
        sheets.whatsNew = true
        try await waitUntil { root.presentedViewController?.isBeingPresented == true }

        let told = Told()
        root.closePresentations { told.closedAll = $0 }

        try await waitUntil(timeout: .seconds(10)) { told.closedAll != nil }
        #expect(told.closedAll == false)
        try await waitUntil { root.presentedViewController.map { !$0.isBeingPresented } == true }
        #expect(await Self.close(root, sheets).closedAll == false)
        #expect(root.presentedViewController != nil)
        #expect(sheets.whatsNew)

        sheets.whatsNew = false
        try await waitUntil { root.presentedViewController == nil }
    }

    @Test("a sheet still sliding up closes once it is up, and then the page is pushed")
    func sheetStillSliding() async throws {
        let sheets = Sheets()
        let window = try Self.show(sheets)
        defer { window.isHidden = true }
        let root = try #require(window.rootViewController)
        sheets.course = true
        try await waitUntil { root.presentedViewController?.isBeingPresented == true }

        let told = Told()
        root.closePresentations { told.closedAll = $0 }

        try await waitUntil(timeout: .seconds(10)) { told.closedAll != nil }
        #expect(told.closedAll == true)
        #expect(root.presentedViewController == nil)
        #expect(!sheets.course)
    }

    @Test("a sheet already sliding down is waited out, and then the page is pushed")
    func sheetSlidingDown() async throws {
        let sheets = Sheets()
        let window = try Self.show(sheets)
        defer { window.isHidden = true }
        let root = try #require(window.rootViewController)
        sheets.course = true
        try await waitUntil { root.presentedViewController.map { !$0.isBeingPresented } == true }
        sheets.course = false
        try await waitUntil { root.presentedViewController?.isBeingDismissed == true }

        let told = Told()
        root.closePresentations { told.closedAll = $0 }

        try await waitUntil(timeout: .seconds(10)) { told.closedAll != nil }
        #expect(told.closedAll == true)
        #expect(root.presentedViewController == nil)
    }

    @Test("a link closes the sheets of the window its page opens in, not those of the key window")
    func ownWindowsSheetsClose() async throws {
        let keySheets = Sheets()
        let keyWindow = try Self.show(keySheets)
        defer { keyWindow.isHidden = true }
        let keyRoot = try #require(keyWindow.rootViewController)
        let sheets = Sheets()
        let host = HostWindow()
        let window = UIWindow(windowScene: try #require(keyWindow.windowScene))
        window.frame = keyWindow.frame
        window.rootViewController = UIHostingController(rootView: Host(sheets: sheets).readsHostWindow(into: host))
        window.isHidden = false
        defer { window.isHidden = true }
        let root = try #require(window.rootViewController)
        keySheets.course = true
        sheets.course = true
        try await waitUntil { keyRoot.presentedViewController != nil && root.presentedViewController != nil }
        try await waitUntil { host.window === window }

        let told = Told()
        host.closePresentations { told.closedAll = $0 }

        try await waitUntil(timeout: .seconds(10)) { told.closedAll != nil }
        #expect(told.closedAll == true)
        #expect(root.presentedViewController == nil)
        #expect(!sheets.course)
        #expect(keyRoot.presentedViewController != nil)
        #expect(keySheets.course)
        keySheets.course = false
        try await waitUntil { keyRoot.presentedViewController == nil }
    }

    @Test("A wait for the window's sheets ends once the last one has closed, and at once with none up")
    func presentationsClosedWaitsForTheSheets() async throws {
        let sheets = Sheets()
        let host = HostWindow()
        let window = try Self.show(sheets, host: host)
        defer { window.isHidden = true }
        let root = try #require(window.rootViewController)
        try await waitUntil { host.window === window }
        await host.presentationsClosed()

        sheets.course = true
        try await waitUntil { root.presentedViewController.map { !$0.isBeingPresented } == true }
        let told = Told()
        let waiting = Task {
            await host.presentationsClosed()
            told.closedAll = root.presentedViewController == nil
        }
        for _ in 0..<50 { await Task.yield() }
        #expect(told.closedAll == nil)

        sheets.course = false
        await waiting.value
        #expect(told.closedAll == true)
    }

    @Test("Before the view has seen its window, as on a cold launch, the sheet up in the foreground window is closed")
    func unseenWindowFallsBackToTheForegroundOne() async throws {
        let sheets = Sheets()
        let window = try Self.show(sheets)
        defer { window.isHidden = true }
        let root = try #require(window.rootViewController)
        sheets.course = true
        try await waitUntil { root.presentedViewController.map { !$0.isBeingPresented } == true }

        let host = HostWindow()
        window.makeKey()
        #expect(host.isPresenting)
        let told = Told()
        host.closePresentations { told.closedAll = $0 }

        try await waitUntil(timeout: .seconds(10)) { told.closedAll != nil }
        #expect(told.closedAll == true)
        #expect(root.presentedViewController == nil)
        #expect(!sheets.course)
    }

    @Test("Only the window in front takes a held link, and a view that has not seen its window counts as in front")
    func onlyTheForegroundWindowTakesALink() async throws {
        let front = HostWindow()
        let window = try Self.show(Sheets(), host: front)
        defer { window.isHidden = true }
        let back = HostWindow()
        let other = UIWindow(windowScene: try #require(window.windowScene))
        other.frame = window.frame
        other.rootViewController = UIHostingController(rootView: Color.clear.readsHostWindow(into: back))
        other.isHidden = false
        defer { other.isHidden = true }
        try await waitUntil { front.window === window && back.window === other }

        window.makeKey()
        #expect(front.mayBeForeground)
        #expect(!back.mayBeForeground)
        #expect(HostWindow().mayBeForeground)
        other.makeKey()
        #expect(!front.mayBeForeground)
        #expect(back.mayBeForeground)
    }

    enum Link: String, CaseIterable {
        case bulletin, schoolMail

        var deepLink: DeepLink {
            switch self {
            case .bulletin: .bulletin(4821)
            case .schoolMail: .schoolMail(folder: "INBOX", uid: 7)
            }
        }

        var tab: AppFeature { self == .bulletin ? .announcements : .schoolMail }
    }

    @Test("a bulletin or School Mail link opens its tab once its window's sheets are closed", arguments: Link.allCases)
    func linkOpensItsTabOverClosedSheets(link: Link) async throws {
        let sheets = Sheets()
        let host = HostWindow()
        let window = try Self.show(sheets, host: host)
        defer { window.isHidden = true }
        let root = try #require(window.rootViewController)
        sheets.course = true
        try await waitUntil { root.presentedViewController.map { !$0.isBeingPresented } == true && host.window === window }

        let opened = Opened()
        MainTabView.route(link.deepLink, in: host) { tab in
            opened.tab = tab
            opened.withSheetUp = root.presentedViewController != nil
        }

        try await waitUntil(timeout: .seconds(10)) { opened.tab != nil }
        #expect(opened.tab == link.tab)
        #expect(opened.withSheetUp == false)
        #expect(!sheets.course)
    }

    @MainActor
    private final class Opened {
        var tab: AppFeature?
        var withSheetUp: Bool?
    }

    @MainActor
    private final class Told {
        var closedAll: Bool?
    }
}
#endif
