import SwiftUI

struct FeatureCategorySection: View {
    let category: FeatureCategory
    let features: [AppFeature]
    var onFeatureTap: ((AppFeature) -> Void)? = nil

    @AccountDefault(.courseEvaluationCheck) private var evaluationCheck

    private let columns = [
        GridItem(.flexible(), spacing: TigerDuckTheme.Spacing.md),
        GridItem(.flexible(), spacing: TigerDuckTheme.Spacing.md),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.md) {
            SectionHeader(title: category.displayName)

            LazyVGrid(columns: columns, spacing: TigerDuckTheme.Spacing.md) {
                ForEach(features) { feature in
                    Button {
                        onFeatureTap?(feature)
                    } label: {
                        FeatureCardView(feature: feature, showsDot: showsDot(feature))
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(showsDot(feature) ? Text("a11y_course_evaluation_pending") : Text(verbatim: ""))
                }
            }
            .padding(.horizontal, TigerDuckTheme.Spacing.lg)
        }
    }

    private func showsDot(_ feature: AppFeature) -> Bool {
        feature == .courseEvaluation && evaluationCheck?.showsDot() == true
    }
}
