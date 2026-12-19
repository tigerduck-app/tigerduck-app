import SwiftUI

struct TabEditorView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tabs: [AppFeature] = []
    @State private var tabsWhenOpened: [AppFeature] = []
    @State private var draggingTab: AppFeature?
    @State private var tabDragLocation: CGPoint = .zero
    @State private var tabFingerOffset: CGSize = .zero
    @State private var tabFrames: [String: CGRect] = [:]

    static var addableTitle: String { String(localized: "tab_editor_section_available_tabs") }

    static func addableFeatures(besides tabs: [AppFeature]) -> [AppFeature] {
        guard tabs.count < AppFeature.maxTabs else { return [] }
        return AppFeature.pinnableFeatures.filter { $0 != .more && !tabs.contains($0) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: TigerDuckTheme.Spacing.xl) {
                    VStack(spacing: TigerDuckTheme.Spacing.md) {
                        Text(String(localized: "tab_editor_drag_reorder"))
                            .font(TigerDuckTheme.Typography.caption)
                            .foregroundStyle(Color.textSecondary)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: TigerDuckTheme.Spacing.md) {
                                ForEach(tabs, id: \.self) { feature in
                                    TabPreviewItem(feature: feature, isDragging: draggingTab == feature, tabs: $tabs) {
                                        withAnimation(reduceMotion ? nil : .smoothSpring) {
                                            tabs.removeAll { $0 == feature }
                                        }
                                    }
                                    .opacity(draggingTab == feature ? 0 : 1)
                                    .settingsItem(feature.displayName, tile: true)
                                    .background(
                                        GeometryReader { geo in
                                            Color.clear.preference(
                                                key: TabFrameKey.self,
                                                value: [feature.rawValue: geo.frame(in: .named("tabList"))]
                                            )
                                        }
                                    )
                                    .gesture(
                                        DragGesture(minimumDistance: 1, coordinateSpace: .named("tabList"))
                                            .onChanged { value in
                                                if draggingTab == nil {
                                                    draggingTab = feature
                                                    if let frame = tabFrames[feature.rawValue] {
                                                        tabFingerOffset = CGSize(
                                                            width: value.startLocation.x - frame.midX,
                                                            height: value.startLocation.y - frame.midY
                                                        )
                                                    }
                                                }
                                                tabDragLocation = value.location
                                                reorderTabsIfNeeded(at: value.location)
                                            }
                                            .onEnded { _ in
                                                withAnimation(reduceMotion ? nil : .smoothSpring) {
                                                    draggingTab = nil
                                                }
                                            }
                                    )
                                }

                                VStack(spacing: 4) {
                                    Image(systemName: AppFeature.more.iconName)
                                        .font(.title3)
                                    Text(AppFeature.more.displayName)
                                        .font(.caption2)
                                }
                                .foregroundStyle(Color.textSecondary)
                                .frame(width: 56)
                                .opacity(0.5)
                            }
                            .padding(.horizontal, TigerDuckTheme.Spacing.lg)
                            .padding(.vertical, TigerDuckTheme.Spacing.md)
                            .coordinateSpace(name: "tabList")
                            .onPreferenceChange(TabFrameKey.self) { tabFrames = $0 }
                            .overlay {
                                if let dragging = draggingTab {
                                    VStack(spacing: 4) {
                                        Image(systemName: dragging.iconName)
                                            .font(.title3)
                                        Text(dragging.displayName)
                                            .font(.caption2)
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(.tint)
                                    .frame(width: 56)
                                    .scaleEffect(1.1)
                                    .shadow(color: .black.opacity(0.3), radius: 8, x: 0, y: 4)
                                    .position(
                                        x: tabDragLocation.x - tabFingerOffset.width,
                                        y: tabDragLocation.y - tabFingerOffset.height
                                    )
                                    .allowsHitTesting(false)
                                }
                            }
                        }
                        .glassCard()
                        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
                    }

                    let addable = Self.addableFeatures(besides: tabs)
                    if !addable.isEmpty {
                        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.md) {
                            Text(Self.addableTitle)
                                .font(TigerDuckTheme.Typography.headline)
                                .foregroundStyle(Color.textPrimary)
                                .padding(.horizontal, TigerDuckTheme.Spacing.lg)

                            LazyVGrid(
                                columns: [GridItem(.flexible()), GridItem(.flexible())],
                                spacing: TigerDuckTheme.Spacing.md
                            ) {
                                ForEach(addable) { feature in
                                    Button {
                                        withAnimation(reduceMotion ? nil : .smoothSpring) {
                                            tabs.append(feature)
                                        }
                                    } label: {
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
                                                .foregroundStyle(.tint)
                                        }
                                        .cardPadding()
                                        .glassCard()
                                    }
                                    .buttonStyle(.plain)
                                    .settingsItem(feature.displayName, section: Self.addableTitle, tile: true)
                                }
                            }
                            .padding(.horizontal, TigerDuckTheme.Spacing.lg)
                        }
                    }

                    let reset = String(localized: "tab_editor_reset_default")
                    Button(reset) {
                        withAnimation(reduceMotion ? nil : .smoothSpring) {
                            tabs = AppFeature.defaultTabs
                        }
                    }
                    .foregroundStyle(.tint)
                    .settingsItem(reset, tile: true)
                    .padding(.bottom)
                }
                .padding(.top, TigerDuckTheme.Spacing.lg)
            }
            .settingsDestination(.tabEditor)
            .background(Color.backgroundPrimary)
            .navigationTitle(String(localized: "tab_editor_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "action_cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "tab_editor_apply_action")) {
                        if tabs != tabsWhenOpened { app.preferences.setConfiguredTabs(tabs, for: app.authService.session.currentSignIn) }
                        dismiss()
                    }
                }
            }
        }
        .onAppear {
            tabsWhenOpened = app.preferences.configuredTabs
            tabs = tabsWhenOpened
        }
    }

    private func reorderTabsIfNeeded(at point: CGPoint) {
        guard let dragging = draggingTab,
              let fromIndex = tabs.firstIndex(of: dragging) else { return }

        for (rawValue, frame) in tabFrames where rawValue != dragging.rawValue {
            if frame.contains(point),
               let feature = AppFeature(rawValue: rawValue),
               let toIndex = tabs.firstIndex(of: feature) {
                // onChanged fires on every gesture tick, and animating here stacks
                // animations that shimmer. Move without animation during the drag;
                // the gesture itself gives visual continuity.
                tabs.move(fromOffsets: IndexSet(integer: fromIndex),
                          toOffset: toIndex > fromIndex ? toIndex + 1 : toIndex)
                return
            }
        }
    }
}

private struct TabFrameKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

private struct TabPreviewItem: View {
    let feature: AppFeature
    let isDragging: Bool
    @Binding var tabs: [AppFeature]
    let onRemove: () -> Void

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: feature.iconName)
                .font(.title3)
            Text(feature.displayName)
                .font(.caption2)
                .lineLimit(1)
        }
        .foregroundStyle(.tint)
        .frame(width: 56)
        .overlay(alignment: .topTrailing) {
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.white, .red)
                    .font(.caption)
            }
            .accessibilityLabel(String(localized: "action_remove"))
            .offset(x: 4, y: -4)
        }
        .reorderAccessibilityActions(
            feature.rawValue, shown: tabs.map(\.rawValue), currentIDs: { tabs.map(\.rawValue) },
            moveAction: { tabs.move(fromOffsets: $0, toOffset: $1) }, onPersist: {}
        )
    }
}
