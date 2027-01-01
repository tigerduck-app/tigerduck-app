import SwiftUI

struct RankingsTrendCard: View {
    let points: [GPATrendPoint]
    @Binding var scope: ScoreViewModel.RankingScope
    let policy: VisualStylePolicy

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.sm) {
            header

            if points.isEmpty {
                Text(String(localized: "score_no_ranking_data"))
                    .font(TigerDuckTheme.Typography.caption)
                    .foregroundStyle(Color.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, TigerDuckTheme.Spacing.lg)
            } else {
                GPATrendChart(points: points, scope: scope)
            }
        }
        .padding(TigerDuckTheme.Spacing.md)
        .presetCard(policy: policy)
        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
    }

    private var header: some View {
        dynamicTypeSize.rowLayout {
            Text(String(localized: "score_gpa_trend_title"))
                .font(TigerDuckTheme.Typography.headline)
                .foregroundStyle(Color.textPrimary)
            Spacer(minLength: 0)
            Picker(String(localized: "score_gpa_trend_title"), selection: $scope) {
                ForEach(ScoreViewModel.RankingScope.allCases) { option in
                    Text(option.displayName).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .fixedSize()
        }
    }
}
