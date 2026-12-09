#if os(iOS)
import SwiftUI

extension WhatsNewPage {
    static let penPals = WhatsNewPage.feature(
        id: "pen-pals",
        visual: .custom { WhatsNewPenPalPairingDemo() },
        title: WhatsNewText(en: "Pen pals", zhHant: "筆友"),
        body: WhatsNewText(
            en: "Scan each other's QR code to become pen pals. Your class tables stay up to date for each other.",
            zhHant: "掃描對方的 QR Code 成為筆友，彼此的課表會自動更新。"
        )
    )

    static let penPalSharing = WhatsNewPage.feature(
        id: "pen-pal-sharing",
        visual: .custom { WhatsNewPenPalSwitchesDemo() },
        title: WhatsNewText(en: "You choose what to share", zhHant: "你決定分享什麼"),
        body: WhatsNewText(
            en: "Live class table updates, subscribed clubs and assignments, each set per pen pal.",
            zhHant: "即時課表更新、訂閱社團、作業，可以對每位筆友分別調整。"
        )
    )
}

struct WhatsNewPenPalPairingDemo: View {
    @Environment(\.whatsNewLanguage) private var language
    @Environment(\.whatsNewPageIsCurrent) private var isCurrent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPaired = false

    var body: some View {
        ZStack {
            if isPaired {
                VStack(spacing: TigerDuckTheme.Spacing.md) {
                    WhatsNewClassTableOwner(showsFriend: true)
                    WhatsNewClassTableGrid(showsFriend: true)
                }
                .transition(reduceMotion ? .opacity : .scale(scale: 0.92).combined(with: .opacity))
            } else {
                code.transition(.opacity)
            }
        }
        .frame(height: 190)
        .padding(.horizontal, TigerDuckTheme.Spacing.xxl)
        .task(id: isCurrent) {
            guard isCurrent else { return }
            isPaired = false
            while !Task.isCancelled {
                try? await AppClock.sleep(until: ContinuousClock.now + .seconds(1.6))
                guard !Task.isCancelled else { return }
                withAnimation(.snappy(duration: 0.3)) { isPaired = true }
                try? await AppClock.sleep(until: ContinuousClock.now + .seconds(2.4))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.25)) { isPaired = false }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WhatsNewText(
            en: "A pen pal's QR code is scanned, and their class table appears.",
            zhHant: "掃描筆友的 QR Code 後，出現對方的課表。"
        ).resolved(for: language))
    }

    private var code: some View {
        ZStack {
            Image(systemName: "viewfinder")
                .font(.system(size: 150, weight: .ultraLight))
                .symbolEffect(.pulse, isActive: !reduceMotion)
            Image(systemName: "qrcode")
                .font(.system(size: 72))
                .foregroundStyle(Color.textPrimary)
        }
        .foregroundStyle(.tint)
    }
}

struct WhatsNewPenPalSwitchesDemo: View {
    @Environment(\.whatsNewLanguage) private var language
    @Environment(\.whatsNewPageIsCurrent) private var isCurrent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var allowed = [true, true, true]

    private static let switches = [
        WhatsNewText(en: "Live class table", zhHant: "即時課表更新"),
        WhatsNewText(en: "Club subscriptions", zhHant: "訂閱社團"),
        WhatsNewText(en: "Assignments", zhHant: "作業"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Self.switches.indices, id: \.self) { index in
                if index > 0 { Divider().padding(.leading, TigerDuckTheme.Spacing.lg) }
                Toggle(Self.switches[index].resolved(for: language), isOn: .constant(allowed[index]))
                    .font(.subheadline)
                    .padding(.horizontal, TigerDuckTheme.Spacing.lg)
                    .padding(.vertical, TigerDuckTheme.Spacing.sm)
            }
        }
        .background(
            Color(uiColor: .secondarySystemBackground),
            in: RoundedRectangle(cornerRadius: TigerDuckTheme.CornerRadius.md, style: .continuous)
        )
        .allowsHitTesting(false)
        .padding(.horizontal, TigerDuckTheme.Spacing.xxl)
        .task(id: isCurrent) {
            guard isCurrent else { return }
            allowed = [true, true, true]
            while !Task.isCancelled {
                for change in [(2, false), (1, false), (2, true), (1, true)] {
                    try? await AppClock.sleep(until: ContinuousClock.now + .seconds(1.1))
                    guard !Task.isCancelled else { return }
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { allowed[change.0] = change.1 }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WhatsNewText(
            en: "A pen pal's three switches: live class table, club subscriptions and assignments.",
            zhHant: "一位筆友的三個開關：即時課表更新、訂閱社團、作業。"
        ).resolved(for: language))
    }
}
#endif
