import SwiftUI

struct ClassroomStateCard<Action: View>: View {
    let title: String
    let policy: VisualStylePolicy
    @ViewBuilder let action: Action

    var body: some View {
        VStack(spacing: 0) {
            EmptyStateView(icon: "calendar", title: title, isCompact: true)
            action
        }
        .padding(.vertical, TigerDuckTheme.Spacing.sm)
        .presetCard(policy: policy)
    }
}

struct NextTeachingDayButton: View {
    let day: Date
    let onSelect: (Date) -> Void

    var body: some View {
        Button {
            onSelect(day)
        } label: {
            HStack(spacing: TigerDuckTheme.Spacing.sm) {
                Text(day.dayWeekdayString)
                    .accessibilityLabel(day.spokenDay)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .accessibilityHidden(true)
            }
            .font(.subheadline.weight(.semibold))
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
    }
}

struct ClassroomSkeleton: View {
    let policy: VisualStylePolicy

    @ScaledMetric(relativeTo: .headline) private var roomWidth: CGFloat = 66

    var body: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.sm) {
            Capsule()
                .fill(Color.textPrimary.opacity(0.12))
                .frame(width: 24, height: 12)
                .padding(.horizontal, TigerDuckTheme.Spacing.xs)
            VStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { index in
                    if index > 0 {
                        Divider().padding(.leading, TigerDuckTheme.Spacing.lg)
                    }
                    HStack(spacing: TigerDuckTheme.Spacing.md) {
                        Capsule()
                            .fill(Color.textPrimary.opacity(0.14))
                            .frame(width: roomWidth, height: 14)
                        Capsule()
                            .fill(Color.textPrimary.opacity(0.08))
                            .frame(height: 6)
                        Capsule()
                            .fill(Color.textPrimary.opacity(0.1))
                            .frame(width: 40, height: 12)
                    }
                    .padding(.horizontal, TigerDuckTheme.Spacing.lg)
                    .frame(height: 50)
                }
            }
            .skeletonShimmer()
            .presetCard(policy: policy)
        }
        .accessibilityRepresentation { ProgressView() }
        .armsLoadingReveal()
    }
}
