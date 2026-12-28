import SwiftUI
import TigerDuckCore

struct GPATrendSummary: View {
    let point: GPATrendPoint?
    let isPicked: Bool
    let series: GPATrendSeries
    let primaryText: Color
    let secondaryText: Color

    var body: some View {
        HStack(spacing: TigerDuckTheme.Spacing.lg) {
            let gpa = GPAText(point.flatMap(series.gpa), isEstimate: point.map(series.isEstimate) == true)
            cell(title: gpaTitle, value: gpa.shown)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("\(gpaTitle), \(gpa.spoken)"))
            cell(
                title: String(localized: "score_rank_class"),
                value: formatRank(point.map(series.rank)?.classRank)
            )
            cell(
                title: String(localized: "score_ranking_dept_label"),
                value: formatRank(point.map(series.rank)?.deptRank)
            )
            Spacer()
        }
    }

    private var gpaTitle: String {
        isPicked
            ? String(format: String(localized: "score_gpa_term_label"), displayTerm(point?.term ?? ""))
            : String(localized: "score_gpa_latest")
    }

    private func cell(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(TigerDuckTheme.Typography.caption2)
                .foregroundStyle(secondaryText)
            Text(value)
                .font(TigerDuckTheme.Typography.headline.monospacedDigit())
                .foregroundStyle(primaryText)
        }
    }

    private func formatRank(_ value: Int?) -> String {
        value.map(String.init) ?? "—"
    }

    private func displayTerm(_ code: String) -> String {
        ScoreTermName.short(code)
    }
}

struct GPAText {
    let shown: String
    let spoken: String

    init(_ gpa: Double?, isEstimate: Bool) {
        let number = gpa.map { String(format: "%.2f", $0) } ?? "—"
        shown = isEstimate ? number + "*" : number
        spoken = isEstimate ? number + ", " + String(localized: "score_gpa_provisional") : number
    }
}

struct GPATrendSeries {
    let points: [GPATrendPoint]
    let scope: ScoreViewModel.RankingScope

    var publishedRuns: [[GPATrendPoint]] {
        var runs: [[GPATrendPoint]] = [[]]
        for point in points {
            if isEstimate(point) {
                if !runs[runs.count - 1].isEmpty { runs.append([]) }
            } else {
                runs[runs.count - 1].append(point)
            }
        }
        return runs.filter { !$0.isEmpty }
    }

    var provisionalSegments: [[GPATrendPoint]] {
        points.indices.compactMap { index in
            guard isEstimate(points[index]) else { return nil }
            return index > 0 ? [points[index - 1], points[index]] : [points[index]]
        }
    }

    var yDomain: ClosedRange<Double> {
        let values = points.compactMap { gpa(for: $0) }
        guard let minV = values.min(), let maxV = values.max() else {
            return 0...4.3
        }
        let lower = max(0, minV - 0.3)
        let upper = min(4.3, maxV + 0.3)
        return lower...upper
    }

    func gpa(for point: GPATrendPoint) -> Double? {
        rank(point).gpa
    }

    func isEstimate(_ point: GPATrendPoint) -> Bool {
        switch scope {
        case .semester: point.semesterIsEstimate
        case .cumulative: point.cumulativeIsEstimate
        }
    }

    func rank(_ point: GPATrendPoint) -> RankingStats {
        switch scope {
        case .semester:   return point.semester
        case .cumulative: return point.cumulative
        }
    }
}
