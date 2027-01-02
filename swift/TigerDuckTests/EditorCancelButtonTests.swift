#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct EditorCancelButtonTests {
    private final class Editor { var closes = 0 }

    private static let cancel = String(localized: "action_cancel")
    private static let discard = String(localized: "action_discard_changes")

    private static func withButton(hasChanges: Bool, _ body: (UIWindow, Editor) async throws -> Void) async throws {
        try await withAccessibilityAutomation {
            let editor = Editor()
            let page = NavigationStack {
                Color.clear.toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        EditorCancelButton(hasChanges: hasChanges) { editor.closes += 1 }
                    }
                }
            }
            let window = try ClubScreensTests.show(page, look: ClubScreensTests.looks[0], height: 812)
            defer { window.isHidden = true }
            try await tap(cancel, in: window)
            try await body(window, editor)
        }
    }

    private static func tap(_ label: String, in window: UIWindow) async throws {
        try await waitUntil { accessibilityElement(labeled: label, in: window) != nil }
        try await Task.sleep(for: .milliseconds(600))
        let frame = try #require(accessibilityElement(labeled: label, in: window)).accessibilityFrame
        try await fingerTap(at: CGPoint(x: frame.midX, y: frame.midY), in: window)
    }

    @Test("without changes Cancel closes at once")
    func closesAtOnce() async throws {
        try await Self.withButton(hasChanges: false) { window, editor in
            try await waitUntil { editor.closes == 1 }
            #expect(accessibilityElement(labeled: Self.discard, in: window) == nil)
        }
    }

    @Test("with changes Cancel asks, and only Discard changes closes")
    func asks() async throws {
        try await Self.withButton(hasChanges: true) { window, editor in
            try await waitUntil { accessibilityElement(labeled: Self.discard, in: window) != nil }
            #expect(editor.closes == 0)
            window.saveSnapshot(as: "editor-cancel")
            try await Self.tap(Self.discard, in: window)
            try await waitUntil { editor.closes == 1 }
        }
    }

    @Observable
    final class Changes { var isOn = false }

    private struct Pushed: View {
        let changes: Changes
        @State var path = [1]

        var body: some View {
            NavigationStack(path: $path) {
                Text("Root").navigationDestination(for: Int.self) { _ in
                    Text("Editor").navigationBarBackButtonHidden().blocksSwipeBack(changes.isOn)
                }
            }
        }
    }

    @Test("a pushed editor takes the swipe back from the left edge only without changes")
    func swipeBack() async throws {
        let changes = Changes()
        let window = try ClubScreensTests.show(Pushed(changes: changes), look: ClubScreensTests.looks[0], height: 812)
        defer { window.isHidden = true }
        let host = try #require(window.rootViewController)
        var swipe: UIGestureRecognizer? { SettingsScreen.navigation(in: host)?.interactivePopGestureRecognizer }
        try await waitUntil { swipe?.isEnabled == true }
        changes.isOn = true
        try await waitUntil { swipe?.isEnabled == false }
        changes.isOn = false
        try await waitUntil { swipe?.isEnabled == true }
    }
}
#endif
