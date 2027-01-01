import SwiftUI

struct TabEditorView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var tabs: [AppFeature] = []
    @State private var tabsWhenOpened: [AppFeature] = []
    @State private var drag = ReorderDrag(.row)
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
                        Button(String(localized: "action_cancel")) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(String(localized: "tab_editor_apply_action")) {
                            finishDrags()
                            app.preferences.setConfiguredTabs(tabs, for: app.authService.session.currentSignIn)
                            dismiss()
                        }
                        .disabled(tabs == tabsWhenOpened)
                    }
                }
        }
        .onAppear {
            tabsWhenOpened = app.preferences.configuredTabs
            tabs = tabsWhenOpened
        }
    }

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
    @State private var gapFrame = CGRect.zero

    private var isFull: Bool { tabs.count >= AppFeature.maxTabs }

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
        .onChange(of: tabs, initial: true) { old, _ in
            withAnimation(old.isEmpty ? nil : motion) { listed = TabEditorView.addableFeatures(besides: tabs) }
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
                            TabPreviewItem(feature: feature, tabs: $tabs, drag: drag) {
                                withAnimation(motion) { tabs.removeAll { $0 == feature } }
                            }
                            .settingsItem(feature.displayName, tile: true)
                        } else {
                            Color.clear
                                .frame(width: TabLabel.width)
                                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { gapFrame = $0 }
                        }
                    }

                    TabLabel(feature: .more)
                        .foregroundStyle(Color.textSecondary)
                        .opacity(0.5)
                }
                .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: gap)
                .padding(.horizontal, TigerDuckTheme.Spacing.lg)
                .padding(.vertical, TigerDuckTheme.Spacing.md)
            }
            .scrollClipDisabled(drag.liftedID != nil)
            .reorderArea(drag, ids: tabs.map(\.rawValue))
            .presetCard()
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rowFrame = $0 }
            .padding(.horizontal, TigerDuckTheme.Spacing.lg)
        }
    }

    private var addable: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.md) {
            Text(TabEditorView.addableTitle)
                .font(TigerDuckTheme.Typography.headline)
                .foregroundStyle(Color.textPrimary)
                .padding(.horizontal, TigerDuckTheme.Spacing.lg)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: TigerDuckTheme.Spacing.md) {
                ForEach(listed) { feature in
                    AddableTab(feature: feature, isFull: isFull, drag: adding, isOverRow: gap != nil) {
                        withAnimation(motion) { tabs.append(feature) }
                    } place: {
                        gap.map { index in
                            ReorderDrag.Place(centre: CGPoint(x: gapFrame.midX, y: gapFrame.midY)) { tabs.insert(feature, at: index) }
                        }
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

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: feature.iconName)
                .font(.title3)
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
}

/// The system's styles dim the whole label of a disabled button.
private struct AddButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.5 : 1)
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
        Button(action: add) {
            HStack {
                Image(systemName: feature.iconName)
                    .foregroundStyle(.tint)
                    .frame(width: 24)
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
        .buttonStyle(AddButtonStyle())
        .disabled(isFull)
        .opacity(isTab ? 0 : 1)
        .overlay {
            if isLifted {
                TabLabel(feature: feature)
                    .foregroundStyle(.tint)
                    .background {
                        ReorderPlate.tab.shape.fill(ReorderPlate.tab.color)
                            .shadow(color: .black.opacity(0.22), radius: 9, y: 5)
                            .padding(-ReorderPlate.tab.outset)
                            .opacity(drag.heldID == id ? 1 : 0)
                    }
                    .offset(drag.grabFromCentre)
                    .opacity(isTab ? 1 : 0)
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: isTab)
        .reorderHandle(id, among: isFull ? [] : [id], in: drag, elsewhere: place) { _, _ in }
        .reorderItem(id, in: drag, plate: ReorderPlate(
            shape: AnyShape(RoundedRectangle(cornerRadius: TigerDuckTheme.CornerRadius.lg, style: .continuous)),
            color: isTab ? .clear : .backgroundPrimary, scale: 1.02
        ))
    }
}

private struct TabPreviewItem: View {
    let feature: AppFeature
    @Binding var tabs: [AppFeature]
    let drag: ReorderDrag
    let onRemove: () -> Void

    private var ids: [String] { tabs.map(\.rawValue) }

    var body: some View {
        TabLabel(feature: feature)
            .foregroundStyle(.tint)
            .contentShape(Rectangle())
            .reorderHandle(feature.rawValue, among: ids, in: drag, hold: 0.15) { id, target in
                ReorderMove.move(id, onto: target, in: ids, moveAction: move)
            }
            .overlay(alignment: .topTrailing) {
                Button(action: onRemove) {
                    RemoveBadge(touchSide: 32)
                }
                .accessibilityLabel(String(localized: "action_remove"))
                .offset(x: 8, y: -8)
                .opacity(drag.heldID == feature.rawValue ? 0 : 1)
            }
            .reorderAccessibilityActions(feature.rawValue, shown: ids, currentIDs: { ids }, moveAction: move, onPersist: {})
            .reorderItem(feature.rawValue, in: drag, plate: .tab)
    }

    private func move(_ offsets: IndexSet, to destination: Int) {
        tabs.move(fromOffsets: offsets, toOffset: destination)
    }
}
