#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct PenPalReportViewTests {
    private static func writes(in view: UIView) -> Bool {
        view.isFirstResponder || view.subviews.contains(where: writes)
    }

    @Test("a finger picks a reason, also while the details are being written, and closes the keyboard with it")
    func aFingerPicksAReason() async throws {
        try await withAccessibilityAutomation {
            let report = PenPalReportView(studentId: "B11300009", name: "Ming", signIn: testSignIn)
            let window = try ClubScreensTests.show(report, look: ClubScreensTests.looks[0])
            defer { window.isHidden = true }
            @MainActor func isPicked(_ reason: String) -> Bool {
                accessibilityElement(labeled: reason, in: window)?.accessibilityTraits.contains(.selected) == true
            }
            let impersonation = String(localized: "pen_pal_report_impersonation")
            let other = String(localized: "pen_pal_report_other")

            try await TouchAreaScreenTests.tap(impersonation, offBy: .zero, in: window) { isPicked(impersonation) }

            try await TouchAreaScreenTests.tap(String(localized: "pen_pal_report_details_hint"), offBy: .zero, in: window) { Self.writes(in: window) }
            try await TouchAreaScreenTests.tap(other, offBy: .zero, in: window) { isPicked(other) }
            try await waitUntil { !Self.writes(in: window) }
        }
    }

    @Test("Cancel asks once any choice was changed, without a word typed", arguments: ["pen_pal_report_impersonation", "pen_pal_report_block"])
    func cancelAsks(choice: String.LocalizationValue) async throws {
        try await withAccessibilityAutomation {
            let report = PenPalReportView(studentId: "B11300009", name: "Ming", signIn: testSignIn)
            let window = try ClubScreensTests.show(report, look: ClubScreensTests.looks[0])
            defer { window.isHidden = true }
            let label = String(localized: choice)
            try await waitUntil { accessibilityElement(labeled: label, in: window) != nil }
            try await Task.sleep(for: .milliseconds(600))
            #expect(try #require(accessibilityElement(labeled: label, in: window)).accessibilityActivate())
            let discard = String(localized: "action_discard_changes")
            try await TouchAreaScreenTests.tap(String(localized: "action_cancel"), offBy: .zero, in: window) {
                accessibilityElement(labeled: discard, in: window) != nil
            }
        }
    }
}
#endif
