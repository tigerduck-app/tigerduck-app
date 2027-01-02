#if os(iOS)
import SwiftUI

struct WhatsNewClassTableOwner: View {
    @Environment(\.whatsNewLanguage) private var language

    var body: some View {
        HStack(spacing: TigerDuckTheme.Spacing.xs) {
            Text(WhatsNewText(en: "Alex", zhHant: "小明").resolved(for: language))
            Image(systemName: "chevron.up.chevron.down")
                .imageScale(.small)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.tint)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

struct WhatsNewClassTableGrid: View {
    @Environment(\.whatsNewLanguage) private var language

    private struct Block: Identifiable {
        let name: WhatsNewText
        let hex: UInt
        let day: Int
        let period: Int
        let span: Int
        var id: String { "\(name.en) \(day) \(period) \(span)" }
    }

    private static let days = 5
    private static let periods = 4
    private static let gap: CGFloat = 3

    private static let blocks: [Block] = [
        Block(name: WhatsNewText(en: "Calculus", zhHant: "微積分"), hex: 0x4ECDC4, day: 0, period: 0, span: 2),
        Block(name: WhatsNewText(en: "Economics", zhHant: "經濟學"), hex: 0xDDA0DD, day: 1, period: 0, span: 1),
        Block(name: WhatsNewText(en: "English", zhHant: "英文"), hex: 0xF7DC6F, day: 2, period: 2, span: 1),
        Block(name: WhatsNewText(en: "Data Structures", zhHant: "資料結構"), hex: 0x2ECC71, day: 3, period: 2, span: 2),
        Block(name: WhatsNewText(en: "PE", zhHant: "體育"), hex: 0xF39C12, day: 4, period: 1, span: 2),
    ]

    var body: some View {
        GeometryReader { proxy in
            let width = (proxy.size.width - Self.gap * CGFloat(Self.days - 1)) / CGFloat(Self.days)
            let height = (proxy.size.height - Self.gap * CGFloat(Self.periods - 1)) / CGFloat(Self.periods)
            let covered = Set(Self.blocks.flatMap { block in
                (block.period..<(block.period + block.span)).map { $0 * Self.days + block.day }
            })
            ZStack(alignment: .topLeading) {
                ForEach(0..<(Self.days * Self.periods), id: \.self) { slot in
                    if !covered.contains(slot) {
                        RoundedRectangle(cornerRadius: TigerDuckTheme.CornerRadius.sm)
                            .fill(Color.emptyCellFill)
                            .frame(width: width, height: height)
                            .offset(x: CGFloat(slot % Self.days) * (width + Self.gap),
                                    y: CGFloat(slot / Self.days) * (height + Self.gap))
                    }
                }
                ForEach(Self.blocks) { block in
                    RoundedRectangle(cornerRadius: TigerDuckTheme.CornerRadius.sm)
                        .fill(Color(hex: block.hex).opacity(0.4))
                        .overlay {
                            Text(block.name.resolved(for: language))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color.textPrimary)
                                .lineLimit(2)
                                .minimumScaleFactor(0.7)
                                .multilineTextAlignment(.center)
                                .padding(2)
                        }
                        .frame(width: width, height: CGFloat(block.span) * height + CGFloat(block.span - 1) * Self.gap)
                        .offset(x: CGFloat(block.day) * (width + Self.gap),
                                y: CGFloat(block.period) * (height + Self.gap))
                }
            }
        }
        .frame(height: 150)
    }
}
#endif
