import SwiftUI

struct FilterChipBar: View {
    var title: String? = nil
    let options: [(id: String, label: String)]
    let selected: Set<String>
    let policy: VisualStylePolicy
    let onToggle: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.xs) {
            if let title {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.textSecondary)
                    .padding(.horizontal, TigerDuckTheme.Spacing.lg)
            }

            ChipStrip {
                ForEach(options, id: \.id) { option in
                    Button {
                        onToggle(option.id)
                    } label: {
                        FilterChip(label: option.label, isSelected: selected.contains(option.id), policy: policy)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct FilterChip: View {
    let label: String
    let isSelected: Bool
    let policy: VisualStylePolicy

    var body: some View {
        Text(label)
            .font(.subheadline)
            .foregroundStyle(labelColor)
            .presetChip(policy: policy, isSelected: isSelected)
            .contentShape(TouchArea())
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var labelColor: Color {
        switch policy.chipStyle {
        case .glass:
            return isSelected ? .white : .textPrimary
        case .filledCapsule:
            return isSelected ? .white : .primary
        }
    }
}

struct ChipStrip<Chips: View>: View {
    @ViewBuilder let chips: Chips

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: TigerDuckTheme.Spacing.sm) { chips }
                .padding(.horizontal, TigerDuckTheme.Spacing.lg)
                .padding(.vertical, TigerDuckTheme.Spacing.xs)
        }
        // A scroll view takes no touch outside its frame, which a chip's touch area is taller than.
        .padding(.vertical, -TigerDuckTheme.Spacing.xs)
    }
}
