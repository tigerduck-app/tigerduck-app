#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct BulletinScreensTests {
    @Test("signed out, the bulletins list asks to sign in inside the width", arguments: ClubScreensTests.looks)
    func signedOut(look: ClubScreensTests.Look) async throws {
        try await withAccessibilityAutomation {
            let window = try ClubScreensTests.show(List { BulletinsSignedOutRow {} }.listStyle(.plain), look: look)
            defer { window.isHidden = true }

            try await waitUntil { ClubScreensTests.shows(String(localized: "common_not_signed_in"), in: window) }

            #expect(ClubScreensTests.shows(String(localized: "bulletin_sign_in_required_message"), in: window))
            #expect(ClubScreensTests.shows(String(localized: "onboarding_sign_in_button"), in: window))
            let root = try #require(window.rootViewController?.view)
            let wide = exposedAccessibilityElements(in: root).filter {
                $0.accessibilityFrame.minX < -0.5 || $0.accessibilityFrame.maxX > window.bounds.width + 0.5
            }
            #expect(wide.isEmpty, "\(wide.map { $0.accessibilityLabel ?? "" })")
            ClubScreensTests.save(window, as: "bulletins-signed-out-\(look.testDescription)")
        }
    }
}
#endif
