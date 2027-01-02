import SwiftUI

struct TabEditorView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var tabs: [AppFeature] = []
    @State private var tabsWhenOpened: [AppFeature] = []
    @State private var drag = ReorderDrag(.grid)
    @State private var adding = ReorderDrag(.column)

    static var addableTitle: String { String(localized: "tab_editor_section_available_tabs") }

    static func addableFeatures(besides tabs: [AppFeature]) -> [AppFeature] {
        AppFeature.pinnableFeatures.filter { $0 != .more && !tabs.contains($0) }
    }

    var body: some View {
        NavigationStack {
            TabEditorPage(tabs: $tabs, drag: drag, adding: adding)
                .settingsDestination(.tabEditor)
                .navigationTitle(String(localized: "tab_editor_title"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        EditorCancelButton(hasChanges: hasChanges) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(String(localized: "tab_editor_apply_action")) {
                            finishDrags()
                            guard !tabs.isEmpty else { return }
                            app.preferences.setConfiguredTabs(tabs, for: app.authService.session.currentSignIn)
                            dismiss()
                        }
                        .disabled(!hasChanges || tabs.isEmpty)
                    }
                }
        }
        .interactiveDismissDisabled(hasChanges)
        .onAppear {
            tabsWhenOpened = app.preferences.configuredTabs
            tabs = tabsWhenOpened
        }
    }

    private var hasChanges: Bool { tabs != tabsWhenOpened }

    private func finishDrags() {
        drag.finish()
        adding.finish()
    }
}

struct TabEditorPage: View {
    @Binding var tabs: [AppFeature]
    let drag: ReorderDrag
    let adding: ReorderDrag

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var listed: [AppFeature] = []
    @State private var rowFrame = CGRect.zero
    @State private var gapFrame: CGRect?

    private var isFull: Bool { tabs.count >= AppFeature.maxTabs }

    private var staying: [AppFeature] {
        drag.isLeaving ? tabs.filter { $0.rawValue != drag.liftedID } : tabs
    }

    private var gap: Int? {
        guard let point = adding.point, rowFrame.insetBy(dx: 0, dy: -TigerDuckTheme.Spacing.lg).contains(point) else { return nil }
        return tabs.count { (drag.frames[$0.rawValue]?.midX ?? 0) < point.x }
    }

    private var places: [AppFeature?] {
        var places: [AppFeature?] = tabs
        if let gap { places.insert(nil, at: gap) }
        return places
    }

    private var motion: Animation? { reduceMotion ? nil : .smoothSpring }

    var body: some View {
        ScrollView {
            VStack(spacing: TigerDuckTheme.Spacing.xl) {
                row.zIndex(1)
                addable.zIndex(adding.liftedID == nil ? 0 : 2)

                let reset = String(localized: "tab_editor_reset_default")
                Button(reset) {
                    drag.finish()
                    adding.finish()
                    withAnimation(motion) { tabs = AppFeature.defaultTabs }
                }
                .foregroundStyle(.tint)
                .settingsItem(reset, tile: true)
                .padding(.bottom)
            }
            .padding(.top, TigerDuckTheme.Spacing.lg)
        }
        .background(Color.backgroundPrimary)
        .onChange(of: staying, initial: true) { old, _ in
            withAnimation(old.isEmpty ? nil : motion) { listed = TabEditorView.addableFeatures(besides: staying) }
        }
    }

    private var row: some View {
        VStack(spacing: TigerDuckTheme.Spacing.md) {
            Text(String(localized: "tab_editor_drag_reorder"))
                .font(TigerDuckTheme.Typography.caption)
                .foregroundStyle(Color.textSecondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: TigerDuckTheme.Spacing.md) {
                    ForEach(places, id: \.self) { feature in
                        if let feature {
                            TabPreviewItem(
                                feature: feature, tabs: $tabs, drag: drag,
                                cardWidth: TwoColumns.cellWidth(rowFrame.width, spacing: TigerDuckTheme.Spacing.md)
                            ) {
                                withAnimation(motion) { tabs.removeAll { $0 == feature } }
                            } place: {
                                guard drag.isLeaving else { return nil }
                                return drag.place(at: adding.frames[feature.rawValue]) { tabs.removeAll { $0 == feature } }
                            }
                            .settingsItem(feature.displayName, tile: true)
                        } else {
                            Color.clear
                                .frame(width: TabLabel.width)
                                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { gapFrame = $0 }
                                .onDisappear { gapFrame = nil }
                        }
                    }

                    TabLabel(feature: .more)
                        .foregroundStyle(Color.textSecondary)
                        .opacity(0.5)
                        .offset(x: drag.isLeaving ? -TabLabel.width - TigerDuckTheme.Spacing.md : 0)
                        .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: drag.isLeaving)
                }
                .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: gap)
                .padding(.horizontal, TigerDuckTheme.Spacing.lg)
                .padding(.vertical, TigerDuckTheme.Spacing.md)
            }
            .scrollClipDisabled(drag.liftedID != nil)
            .reorderArea(drag, ids: tabs.map(\.rawValue))
            .presetCard()
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                rowFrame = $0
                drag.leavesBelow = $0.maxY + TigerDuckTheme.Spacing.lg
            }
            .padding(.horizontal, TigerDuckTheme.Spacing.lg)
        }
    }

    private var addable: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.md) {
            Text(TabEditorView.addableTitle)
                .font(TigerDuckTheme.Typography.headline)
                .foregroundStyle(Color.textPrimary)
                .padding(.horizontal, TigerDuckTheme.Spacing.lg)

            TwoColumns(spacing: TigerDuckTheme.Spacing.md) {
                ForEach(listed) { feature in
                    AddableTab(feature: feature, isFull: isFull, drag: adding, isOverRow: gap != nil) {
                        guard !isFull, !tabs.contains(feature) else { return }
                        withAnimation(motion) { tabs.append(feature) }
                    } place: {
                        gap.map { index in adding.place(at: gapFrame) { tabs.insert(feature, at: index) } }
                    }
                    .opacity(tabs.contains(feature) ? 0 : 1)
                    .settingsItem(feature.displayName, section: TabEditorView.addableTitle, tile: true)
                }
            }
            .padding(.horizontal, TigerDuckTheme.Spacing.lg)
            .reorderArea(adding, ids: listed.map(\.rawValue))
            .sensoryFeedback(trigger: gap) { $1 == nil ? nil : .selection }
        }
    }
}

private struct TabLabel: View {
    static let width: CGFloat = 56
    let feature: AppFeature
    @ScaledMetric(relativeTo: .title3) private var iconHeight = 26.0

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: feature.iconName)
                .font(.title3)
                .frame(height: iconHeight)
            Text(feature.displayName)
                .font(.caption2)
                .lineLimit(1)
        }
        .frame(width: Self.width)
    }
}

private extension ReorderPlate {
    static let tab = ReorderPlate(
        shape: AnyShape(RoundedRectangle(cornerRadius: TigerDuckTheme.CornerRadius.md, style: .continuous)),
        color: .secondarySystemGroupedBackgroundCompat, outset: 6
    )
    static let card = ReorderPlate(
        shape: AnyShape(RoundedRectangle(cornerRadius: TigerDuckTheme.CornerRadius.lg, style: .continuous)), scale: 1.02
    )

    func showing(_ isShown: Bool) -> ReorderPlate {
        var plate = self
        if !isShown { plate.color = .clear }
        return plate
    }
}

/// The system's styles dim the whole label of a disabled button.
private struct AddButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.5 : 1)
    }
}

private struct TabCard: View {
    let feature: AppFeature
    let isFull: Bool

    var body: some View {
        HStack {
            Image(systemName: feature.iconName)
                .foregroundStyle(.tint)
                .frame(width: 24, height: 24)
            Text(feature.displayName)
                .font(TigerDuckTheme.Typography.body)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
            Spacer()
            Image(systemName: "plus.circle.fill")
                .foregroundStyle(isFull ? AnyShapeStyle(Color(.tertiaryLabel)) : AnyShapeStyle(.tint))
        }
        .cardPadding()
        .presetCard()
    }
}

private struct AddableTab: View {
    let feature: AppFeature
    let isFull: Bool
    let drag: ReorderDrag
    let isOverRow: Bool
    let add: () -> Void
    let place: () -> ReorderDrag.Place?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var id: String { feature.rawValue }

    var body: some View {
        let isLifted = drag.liftedID == id
        let isTab = isLifted && isOverRow
        Button(action: add) { TabCard(feature: feature, isFull: isFull) }
        .buttonStyle(AddButtonStyle())
        .disabled(isFull)
        .opacity(isTab ? 0 : 1)
        .overlay {
            if isLifted {
                TabLabel(feature: feature)
                    .foregroundStyle(.tint)
                    .plate(.tab, isShown: drag.heldID == id)
                    .offset(drag.grabFromCentre)
                    .opacity(isTab ? 1 : 0)
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: isTab)
        .reorderHandle(id, among: isFull ? [] : [id], in: drag, elsewhere: place) { _, _ in }
        .reorderItem(id, in: drag, plate: .card.showing(!isTab))
    }
}

private struct TabPreviewItem: View {
    let feature: AppFeature
    @Binding var tabs: [AppFeature]
    let drag: ReorderDrag
    let cardWidth: CGFloat
    let onRemove: () -> Void
    let place: () -> ReorderDrag.Place?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var ids: [String] { tabs.map(\.rawValue) }

    var body: some View {
        let isLifted = drag.liftedID == feature.rawValue
        let isHeld = drag.heldID == feature.rawValue
        let isCard = isLifted && drag.isLeaving
        TabLabel(feature: feature)
            .foregroundStyle(.tint)
            .opacity(isCard ? 0 : 1)
            .overlay {
                if isLifted {
                    TabCard(feature: feature, isFull: false)
                        .frame(width: cardWidth)
                        .plate(.card, isShown: isHeld)
                        .offset(drag.grabFromCentre)
                        .opacity(isCard ? 1 : 0)
                }
            }
            .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: isCard)
            .contentShape(Rectangle())
            .reorderHandle(feature.rawValue, among: ids, in: drag, hold: 0.15, elsewhere: place) { id, target in
                ReorderMove.move(id, onto: target, in: ids, moveAction: move)
            }
            .overlay(alignment: .topTrailing) {
                Button(action: onRemove) {
                    RemoveBadge(touchSide: 32)
                }
                .accessibilityLabel(String(localized: "action_remove"))
                .offset(x: 8, y: -8)
                .opacity(isHeld || isCard ? 0 : 1)
            }
            .reorderAccessibilityActions(feature.rawValue, shown: ids, currentIDs: { ids }, moveAction: move, onPersist: {})
            .reorderItem(feature.rawValue, in: drag, plate: isCard ? .card.showing(false) : .tab)
    }

    private func move(_ offsets: IndexSet, to destination: Int) {
        tabs.move(fromOffsets: offsets, toOffset: destination)
    }
}
