#if os(iOS)
import SwiftUI
import Testing
import TigerDuckCore
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct ArchiveScreensTests {
    private static var language: String { Bundle.main.preferredLocalizations.first ?? "en" }
    private static let longName = "\u{671F}\u{4E2D}\u{5C08}\u{984C}\u{5831}\u{544A}_\u{7B2C}\u{4E09}\u{7D44}_final_revision_2026_v12.pdf"

    static let looks = ClubScreensTests.looks + [ClubScreensTests.Look(style: .dark, textSize: .accessibilityExtraExtraExtraLarge)]

    private static func browser(
        _ name: String, path: [ArchiveFolder] = [], limits: ArchiveLimits = ArchiveLimits()
    ) throws -> (ArchiveBrowser, URL) {
        let session = try ArchiveReaderTests.folder()
        return (ArchiveBrowser(archive: try ArchiveReaderTests.fixture(name), session: session, path: path, limits: limits), session)
    }

    private static func save(_ window: UIWindow, _ state: String, _ look: ClubScreensTests.Look, title: String) async throws {
        try await waitUntil { barTitle(in: window) == title }
        window.saveSnapshot(as: "archive-\(state)-\(look.testDescription)-\(language)")
    }

    private static func staysInWindow(_ labels: [String], in window: UIWindow) throws {
        for label in labels {
            let row = try #require(accessibilityElement(labeled: label, in: window), "\(label)")
            #expect(row.accessibilityFrame.minX >= 0 && row.accessibilityFrame.maxX <= window.bounds.maxX + 0.5, "\(label)")
        }
    }

    private static func barTitle(in view: UIView) -> String? {
        if let bar = view as? UINavigationBar, let title = bar.topItem?.title, !title.isEmpty { return title }
        return view.subviews.lazy.compactMap(barTitle(in:)).first
    }

    @Test("the top of an archive lists its folders with their counts, then its files", arguments: looks)
    func root(look: ClubScreensTests.Look) async throws {
        try await withAccessibilityAutomation {
            let (browser, session) = try Self.browser("lab4_starter.zip")
            defer { try? FileManager.default.removeItem(at: session) }
            let window = try ClubScreensTests.show(browser, look: look)
            defer { window.isHidden = true }
            try await waitUntil { accessibilityElement(labeled: "docs", in: window) != nil }
            try await Self.save(window, "root", look, title: "lab4_starter.zip")

            let folder = String(localized: "file_viewer_archive_folder")
            #expect(accessibilityElement(labeled: "docs", in: window)?.accessibilityValue == "\(folder), 4")
            #expect(accessibilityElement(labeled: "samples", in: window)?.accessibilityValue == "\(folder), 128")
            let names = exposedAccessibilityLabels(in: window)
            let order = ["docs", "samples", "src", "tests", "Makefile", "README.md"].compactMap { names.firstIndex(of: $0) }
            #expect(order == order.sorted() && order.count == 6)
            try Self.staysInWindow(["docs", "samples", "README.md"], in: window)
        }
    }

    @Test("a folder of an archive lists its files with their dates, sizes and types", arguments: looks)
    func folder(look: ClubScreensTests.Look) async throws {
        try await withAccessibilityAutomation {
            let (browser, session) = try Self.browser("lab4_starter.zip", path: [ArchiveFolder(path: "docs", name: "docs")])
            defer { try? FileManager.default.removeItem(at: session) }
            let window = try ClubScreensTests.show(browser, look: look, height: 1200)
            defer { window.isHidden = true }
            try await waitUntil { accessibilityElement(labeled: "protocol.pdf", in: window) != nil }
            try await Self.save(window, "folder", look, title: "docs")

            let pdf = try #require(accessibilityElement(labeled: "protocol.pdf", in: window))
            let modified = try #require(TaipeiTime.calendar.date(from: DateComponents(year: 2026, month: 11, day: 3, hour: 12)))
            #expect(pdf.accessibilityValue?.hasPrefix("\(modified.shortDateString(spoken: true)) · ") == true)
            #expect(pdf.accessibilityValue?.hasSuffix(" · PDF") == true)
            try Self.staysInWindow(["diagram.png", "protocol.pdf", "report_template.docx", "rubric.pdf"], in: window)
        }
    }

    @Test("a file in an archive opens in Quick Look", arguments: looks)
    func file(look: ClubScreensTests.Look) async throws {
        try await withAccessibilityAutomation {
            let (browser, session) = try Self.browser("lab4_starter.zip")
            defer { try? FileManager.default.removeItem(at: session) }
            let window = try ClubScreensTests.show(browser, look: look)
            defer { window.isHidden = true }
            try await waitUntil { accessibilityElement(labeled: Self.longName, in: window) != nil }
            try Self.staysInWindow([Self.longName], in: window)
            _ = accessibilityElement(labeled: Self.longName, in: window)?.accessibilityActivate()
            try await waitUntil { window.rootViewController?.presentedViewController != nil }
            let shown = try #require(window.rootViewController?.presentedViewController)
            // Quick Look titles its bar once the file has loaded. Its first start on a new simulator
            // has taken over a minute on CI.
            try await waitUntil(timeout: .seconds(180)) { shown.transitionCoordinator == nil && Self.barTitle(in: shown.view) != nil }
            window.saveSnapshot(as: "archive-file-\(look.testDescription)-\(Self.language)")
            window.rootViewController?.dismiss(animated: false)
        }
    }

    @Test("an archive that can't be read says why and offers another app", arguments: looks)
    func failed(look: ClubScreensTests.Look) async throws {
        try await withAccessibilityAutomation {
            let (browser, session) = try Self.browser("archive-locked-names.7z")
            defer { try? FileManager.default.removeItem(at: session) }
            let window = try ClubScreensTests.show(browser, look: look)
            defer { window.isHidden = true }
            let reason = String(localized: "file_viewer_archive_password")
            try await waitUntil { ClubScreensTests.shows(reason, in: window) }
            try await Self.save(window, "failed", look, title: "archive-locked-names.7z")
            #expect(ClubScreensTests.shows(String(localized: "file_viewer_cannot_show"), in: window))
            #expect(ClubScreensTests.shows(String(localized: "file_viewer_open_elsewhere"), in: window))
        }
    }

    @Test("a listing cut short says how many items it shows", arguments: looks)
    func truncated(look: ClubScreensTests.Look) async throws {
        try await withAccessibilityAutomation {
            let (browser, session) = try Self.browser("lab4_starter.zip", limits: ArchiveLimits(maxItems: 10))
            defer { try? FileManager.default.removeItem(at: session) }
            let window = try ClubScreensTests.show(browser, look: look)
            defer { window.isHidden = true }
            let footer = String(format: String(localized: "file_viewer_archive_truncated"), 10.formatted())
            try await waitUntil { ClubScreensTests.shows(footer, in: window) }
            try await Self.save(window, "truncated", look, title: "lab4_starter.zip")
        }
    }

    @Test("an archive opened over another releases the other's folder, and closing it releases its own")
    func replaced() async throws {
        try await withAccessibilityAutomation {
            let choice = PreviewChoice()
            let window = try ClubScreensTests.show(PreviewHost(choice: choice), look: Self.looks[0])
            defer { window.isHidden = true }
            let root = ArchiveCache.shared.root
            func sessions() -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [] }
            choice.url = try ArchiveReaderTests.fixture("lab4_starter.zip")
            try await waitUntil { Self.barTitle(in: window) == "lab4_starter.zip" && sessions().count == 1 }
            let first = sessions()
            choice.url = try ArchiveReaderTests.fixture("archive-sample.zip")
            try await waitUntil { Self.barTitle(in: window) == "archive-sample.zip" && sessions().count == 1 && sessions() != first }
            window.rootViewController?.closePresentations { _ in }
            try await waitUntil { window.rootViewController?.presentedViewController == nil && sessions().isEmpty }
            #expect(choice.url == nil)
        }
    }

    @Test("files locked by a password show a lock and say why", arguments: looks)
    func locked(look: ClubScreensTests.Look) async throws {
        try await withAccessibilityAutomation {
            let (browser, session) = try Self.browser("archive-password.zip")
            defer { try? FileManager.default.removeItem(at: session) }
            let window = try ClubScreensTests.show(browser, look: look)
            defer { window.isHidden = true }
            try await waitUntil { accessibilityElement(labeled: "README.md", in: window) != nil }
            try await Self.save(window, "locked", look, title: "archive-password.zip")
            let reason = String(localized: "file_viewer_archive_password")
            #expect(accessibilityElement(labeled: "README.md", in: window)?.accessibilityValue?.contains(reason) == true)
            try Self.staysInWindow(["docs", "README.md"], in: window)
        }
    }
}

@Observable
private final class PreviewChoice {
    var url: URL?
}

private struct PreviewHost: View {
    @Bindable var choice: PreviewChoice

    var body: some View {
        Color.clear.filePreview($choice.url)
    }
}
#endif
