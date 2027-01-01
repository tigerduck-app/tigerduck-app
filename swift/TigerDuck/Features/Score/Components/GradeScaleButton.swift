import SwiftUI

struct GradeScaleButton: View {
    enum Placement { case header, toolbar }

    var placement = Placement.header

    @State private var isShown = false

    var body: some View {
        Group {
            switch placement {
            case .header:
                Button(action: show) { glyph.headerControlLabel() }
                    .buttonStyle(.borderless)
                    .headerCircle()
            case .toolbar:
                Button(action: show) { glyph }
            }
        }
        .accessibilityLabel(String(localized: "score_grade_scale"))
        .popover(isPresented: $isShown, arrowEdge: .top) {
            GradeScaleTable().presentationCompactAdaptation(.popover)
        }
    }

    private var glyph: some View { GradeScaleGlyph().dynamicTypeSize(...DynamicTypeSize.xxxLarge) }

    /// UIKit drops every touch until a popover's animation ends, about a second.
    private func show() { withTransaction(\.disablesAnimations, true) { isShown = true } }
}

private struct GradeScaleGlyph: View {
    @ScaledMetric(relativeTo: .subheadline) private var unit: CGFloat = 1

    var body: some View {
        HStack(alignment: .bottom, spacing: 1.5 * unit) {
            ForEach([11, 16, 7.5] as [CGFloat], id: \.self) { height in
                UnevenRoundedRectangle(topLeadingRadius: 1.5 * unit, topTrailingRadius: 1.5 * unit)
                    .fill(.tint)
                    .frame(width: 5.5 * unit, height: height * unit)
            }
        }
    }
}

struct GradeScaleTable: View {
    var body: some View {
        GradeScaleRows().dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

private struct GradeScaleRows: View {
    @ScaledMetric(relativeTo: .subheadline) private var unit: CGFloat = 1

    var body: some View {
        ScrollView {
            ViewThatFits(in: .horizontal) {
                rows(showsBars: true)
                rows(showsBars: false)
            }
            .font(.subheadline.monospacedDigit())
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func rows(showsBars: Bool) -> some View {
        Grid(alignment: .leading, horizontalSpacing: (showsBars ? 10 : 14) * unit, verticalSpacing: 7 * unit) {
            ForEach(NTUSTGradePoints.bands, id: \.letter) { band in
                let color = ScoreColor.grade(band.letter)
                GridRow {
                    Text(verbatim: band.letter).fontWeight(.bold).foregroundStyle(color)
                    if showsBars { bar(band.points / 4.3, color: color) }
                    Text(verbatim: Self.points(band))
                    Text(verbatim: Self.scores(band)).foregroundStyle(Color.textSecondary).padding(.leading, 12 * unit)
                }
                .lineLimit(1)
            }
        }
        .fixedSize()
        .accessibilityHidden(true)
        .overlay {
            VStack(spacing: 0) {
                ForEach(NTUSTGradePoints.bands, id: \.letter) { band in
                    Color.clear
                        .accessibilityElement()
                        .accessibilityLabel(Text(verbatim: "\(band.letter), \(Self.points(band)), \(Self.scores(band))"))
                }
            }
        }
    }

    private func bar(_ share: Double, color: Color) -> some View {
        let width = 110 * unit
        return Capsule().fill(Color.textPrimary.opacity(0.07))
            .overlay(alignment: .leading) { Capsule().fill(color.opacity(0.8)).frame(width: width * share) }
            .frame(width: width, height: 8)
    }

    private static func points(_ band: NTUSTGradePoints.Band) -> String {
        band.points.formatted(.number.precision(.fractionLength(1)))
    }

    private static func scores(_ band: NTUSTGradePoints.Band) -> String {
        let range = band.scores
        return range.count == 1 ? "\(range.lowerBound)" : "\(range.lowerBound)–\(range.upperBound)"
    }
}
