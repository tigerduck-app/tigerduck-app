#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import TigerDuck

@MainActor
@Suite(.serialized)
struct VoiceOverStateTests {
    @Test("a term reads as its school year and semester, long and short")
    func termNames() {
        let first = String(localized: "score_semester_first_short")
        let second = String(localized: "score_semester_second_short")
        #expect(ScoreTermName.long("1141") == String(format: String(localized: "score_academic_year_semester"), "114", first))
        #expect(ScoreTermName.long("1142") == String(format: String(localized: "score_academic_year_semester"), "114", second))
        #expect(ScoreTermName.short("1141") == "114-\(first)")
        #expect(ScoreTermName.short("114H") == "114-H")
        #expect(ScoreTermName.long("bad") == "bad")
    }

    @Test("a score term's header tells VoiceOver whether its courses are shown", arguments: [true, false])
    func termHeaderExpandedStatus(collapsed: Bool) async throws {
        try await withAccessibilityAutomation {
            let section = SemesterSection(
                term: "1141", courses: [], gpaPoint: nil, isCollapsed: collapsed,
                policy: VisualStylePolicy(preset: .default), onToggle: {}, pickGrade: { _, _ in }, onCourseTap: { _ in }
            )
            let window = Self.show(section)
            defer { window.isHidden = true }
            let label = [ScoreTermName.long("1141"), String(format: String(localized: "score_course_credits"), 0.0.creditsText)]
                .joined(separator: ", ")
            try await waitUntil { accessibilityElement(labeled: label, in: window) != nil }
            let header = try #require(accessibilityElement(labeled: label, in: window))
            #expect(header.accessibilityExpandedStatus == (collapsed ? .collapsed : .expanded))
        }
    }

    @Test("an unread message's row says it is unread")
    func unreadMailRow() async throws {
        try await withAccessibilityAutomation {
            let summary = MailSummary(
                uid: 1, fromName: "Registry", fromAddress: "registry@mail.ntust.edu.tw", to: nil, cc: nil,
                subject: "Exam rooms", date: nil, isSeen: false, isAnswered: false, isDeleted: false,
                size: nil, hasAttachments: false, isExternal: false
            )
            let window = Self.show(Button {} label: {
                MailRowView(summary: summary, showsFlag: false, policy: VisualStylePolicy(preset: .default))
            })
            defer { window.isHidden = true }
            let unread = String(localized: "bulletin_unread_dot_label")
            try await waitUntil { exposedAccessibilityLabels(in: window).contains { $0.contains("Exam rooms") } }
            #expect(exposedAccessibilityLabels(in: window).contains { $0.contains(unread) })
        }
    }

    private static func show(_ view: some View) -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = UIHostingController(rootView: view.frame(maxHeight: .infinity, alignment: .top))
        window.makeKeyAndVisible()
        return window
    }
}

struct TintContrastTests {
    private static let lightCard = 0xFCFCFD
    private static let lightPage = 0xF2F2F7
    private static let darkCard = 0x181818
    private static let darkList = 0x1C1C1E

    @Test("badge, empty classroom and status text colours read at 4.5:1 on their grounds in both themes")
    func tintsRead() {
        let badges = [TigerDuckTheme.Tint.orange, TigerDuckTheme.Tint.grey, TigerDuckTheme.Tint.purple, TigerDuckTheme.Tint.red].map { ($0, true) }
        for (tint, onFill) in badges + [(TigerDuckTheme.Tint.green, true), (TigerDuckTheme.Tint.green, false)] {
            for (scheme, card) in [(ColorScheme.light, Self.lightCard), (.light, Self.lightPage), (.dark, Self.darkCard), (.dark, Self.darkList)] {
                let ink = Self.hex(tint, scheme)
                let ground = onFill ? Self.mix(ink, over: card, alpha: TintBadge.fillOpacity) : card
                #expect(Self.contrast(ink, ground) >= 4.5, "\(String(ink, radix: 16)) on \(String(ground, radix: 16))")
            }
        }
        #expect(Self.contrast(Self.hex(.badgeRedText, .dark), Self.darkList) >= 4.5)
        #expect(Self.contrast(Self.hex(.badgeRedText, .light), Self.lightCard) >= 4.5)
    }

    private static func hex(_ color: Color, _ scheme: ColorScheme) -> Int {
        var environment = EnvironmentValues()
        environment.colorScheme = scheme
        let resolved = color.resolve(in: environment)
        return [resolved.red, resolved.green, resolved.blue].reduce(0) { $0 << 8 | Int(($1 * 255).rounded()) }
    }

    private static func mix(_ top: Int, over bottom: Int, alpha: Double) -> Int {
        [16, 8, 0].reduce(0) { result, shift in
            let channel = Double((top >> shift) & 0xFF) * alpha + Double((bottom >> shift) & 0xFF) * (1 - alpha)
            return result | Int(channel.rounded()) << shift
        }
    }

    private static func contrast(_ first: Int, _ second: Int) -> Double {
        let (a, b) = (luminance(first), luminance(second))
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    private static func luminance(_ hex: Int) -> Double {
        let channels = [16, 8, 0].map { shift -> Double in
            let value = Double((hex >> shift) & 0xFF) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
    }
}
#endif
