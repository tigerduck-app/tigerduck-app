import SwiftUI

struct BuildingSection<Unread: View>: View {
    let directory: BuildingDirectory
    let shown: String
    let period: Int
    let ended: Int
    let policy: VisualStylePolicy
    let name: (String) -> String
    let onPick: (String) -> Void
    let onMove: (IndexSet, Int) -> Void
    let onNextPeriod: (() -> Void)?
    let onRoom: (RoomUsage) -> Void
    @ViewBuilder let unread: Unread

    @ScaledMetric(relativeTo: .largeTitle) private var glyphSize: CGFloat = 34
    @ScaledMetric(relativeTo: .body) private var nextButtonSize: CGFloat = 36

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name(shown))
                .font(TigerDuckTheme.Typography.title)
                .foregroundStyle(policy.primaryTextColor)
                .padding(.horizontal, TigerDuckTheme.Spacing.lg)
            BuildingChips(
                buildings: directory.buildings, shown: shown, policy: policy, name: name, onPick: onPick, onMove: onMove
            )
            .padding(.top, TigerDuckTheme.Spacing.md)
            .zIndex(1)
            let floors = directory.floors(of: shown)
            if directory.buildings.contains(where: { $0.code == shown && $0.free == nil }) {
                unread
                    .padding(.horizontal, TigerDuckTheme.Spacing.lg)
                    .padding(.top, TigerDuckTheme.Spacing.lg)
            } else if floors.isEmpty {
                noFreeRoom
                    .padding(.horizontal, TigerDuckTheme.Spacing.lg)
                    .padding(.top, TigerDuckTheme.Spacing.lg)
            } else {
                ForEach(floors) { floor in
                    floorCard(floor)
                        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
                        .padding(.top, TigerDuckTheme.Spacing.lg)
                }
            }
        }
    }

    private func floorCard(_ floor: BuildingDirectory.Floor) -> some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.xs) {
            Text(floor.label)
                .font(.footnote.weight(.bold))
                .foregroundStyle(policy.secondaryTextColor)
                .padding(.horizontal, TigerDuckTheme.Spacing.xs)
            VStack(spacing: 0) {
                ForEach(Array(floor.rooms.enumerated()), id: \.element.id) { index, room in
                    if index > 0 {
                        Divider().padding(.leading, TigerDuckTheme.Spacing.lg)
                    }
                    RoomRow(room: room, period: period, ended: ended, policy: policy, onRoom: onRoom)
                }
            }
            .presetCard(policy: policy)
        }
    }

    private var noFreeRoom: some View {
        VStack(spacing: TigerDuckTheme.Spacing.md) {
            Image(systemName: "building.2")
                .font(.system(size: glyphSize))
                .foregroundStyle(policy.secondaryTextColor)
                .accessibilityHidden(true)
            Text(String(localized: "empty_classroom_no_free_rooms"))
                .font(.headline)
                .foregroundStyle(policy.primaryTextColor)
                .multilineTextAlignment(.center)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: TigerDuckTheme.Spacing.sm) { ways }
                VStack(spacing: TigerDuckTheme.Spacing.sm) { ways }
            }
        }
        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
        .padding(.vertical, TigerDuckTheme.Spacing.xl)
        .frame(maxWidth: .infinity)
        .presetCard(policy: policy)
    }

    @ViewBuilder
    private var ways: some View {
        ForEach(directory.nearby(shown)) { building in
            BuildingChip(building: building, isSelected: false, policy: policy, name: name(building.code)) { onPick(building.code) }
        }
        if let onNextPeriod {
            Button(action: onNextPeriod) {
                Image(systemName: "chevron.right")
                    .font(.body.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: nextButtonSize, height: nextButtonSize)
                    .background(Circle().fill(.tint))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "a11y_empty_classroom_next_period"))
        }
    }
}
