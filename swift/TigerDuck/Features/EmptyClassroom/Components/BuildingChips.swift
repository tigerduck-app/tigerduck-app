import SwiftUI

struct BuildingChips: View {
    let buildings: [BuildingDirectory.Building]
    let shown: String
    let policy: VisualStylePolicy
    let name: (String) -> String
    let onPick: (String) -> Void
    let onMove: (IndexSet, Int) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragged: ReorderDragPayload?
    @State private var didReorder = false

    private static let containerID = "buildings"

    private var codes: [String] { buildings.map(\.code) }

    var body: some View {
        ScrollViewReader { proxy in
            ChipStrip {
                ForEach(buildings) { building in
                    chip(building).id(building.code)
                }
            }
            .onDrop(
                of: [.tigerDuckReorderPayload],
                delegate: ReorderContainerDropDelegate(
                    expectedKind: .building, containerID: Self.containerID,
                    activePayload: $dragged, didReorder: $didReorder, onPersist: {}
                )
            )
            .onAppear { proxy.scrollTo(shown, anchor: .center) }
            .onChange(of: shown) { _, code in
                withAnimation(reduceMotion ? nil : .smoothSpring) {
                    proxy.scrollTo(code, anchor: .center)
                }
            }
        }
    }

    private func chip(_ building: BuildingDirectory.Building) -> some View {
        let payload = ReorderDragPayload(id: building.code, kind: .building, containerID: Self.containerID)
        let chip = BuildingChip(
            building: building, isSelected: building.code == shown, policy: policy, name: name(building.code)
        ) { onPick(building.code) }
        return chip
            .reorderAccessibilityActions(
                building.code, shown: codes, currentIDs: { codes }, moveAction: onMove, onPersist: {}
            )
            .contentShape(.dragPreview, Capsule())
            .draggable(payload) {
                chip.contentShape(.dragPreview, Capsule()).onAppear { dragged = payload }
            }
            .onDrop(
                of: [.tigerDuckReorderPayload],
                delegate: ReorderDropDelegate(
                    targetID: building.code,
                    expectedKind: .building,
                    containerID: Self.containerID,
                    activePayload: $dragged,
                    didReorder: $didReorder,
                    currentIDs: { codes },
                    moveAction: onMove,
                    onPersist: {}
                )
            )
    }
}

struct BuildingChip: View {
    let building: BuildingDirectory.Building
    let isSelected: Bool
    let policy: VisualStylePolicy
    let name: String
    let onPick: () -> Void

    var body: some View {
        Button(action: onPick) {
            HStack(spacing: TigerDuckTheme.Spacing.sm) {
                Text(building.code)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(isSelected ? Color.white : policy.primaryTextColor)
                count(building.free?.count)
            }
            .presetChip(policy: policy, isSelected: isSelected)
            .contentShape(TouchArea())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(building.free.map { String(format: String(localized: "a11y_empty_classroom_free_count"), $0.count) } ?? "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func count(_ count: Int?) -> some View {
        let hasFree = (count ?? 0) > 0
        let fill: Color = isSelected ? .white.opacity(0.24) : hasFree ? TigerDuckTheme.Tint.green.opacity(0.18) : Color.textPrimary.opacity(0.08)
        let text: Color = isSelected ? .white : hasFree ? TigerDuckTheme.Tint.green : policy.secondaryTextColor
        return Text(count ?? 0, format: .number)
            .font(.footnote.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(text)
            .opacity(count == nil ? 0 : 1)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .frame(minWidth: 24)
            .background(Capsule().fill(fill))
    }
}
