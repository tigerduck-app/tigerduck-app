import SwiftUI

struct TabEditorView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tabs: [AppFeature] = []
    @State private var tabsWhenOpened: [AppFeature] = []
    @State private var drag = ReorderDrag(.row)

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
                                    TabPreviewItem(feature: feature, tabs: $tabs, drag: drag) {
                                        withAnimation(reduceMotion ? nil : .smoothSpring) {
                                            tabs.removeAll { $0 == feature }
                                        }
                                    }
                                    .settingsItem(feature.displayName, tile: true)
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
                        }
                        .scrollClipDisabled(drag.liftedID != nil)
                        .reorderArea(drag, ids: tabs.map(\.rawValue))
                        .presetCard()
                        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
                    }
                    .zIndex(1)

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
                                        .presetCard()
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
                        drag.finish()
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
                        drag.finish()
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
}

private struct TabPreviewItem: View {
    let feature: AppFeature
    @Binding var tabs: [AppFeature]
    let drag: ReorderDrag
    let onRemove: () -> Void

    private var ids: [String] { tabs.map(\.rawValue) }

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
        .reorderItem(feature.rawValue, in: drag, plate: ReorderPlate(
            shape: AnyShape(RoundedRectangle(cornerRadius: TigerDuckTheme.CornerRadius.md, style: .continuous)),
            color: .secondarySystemGroupedBackgroundCompat, outset: 6
        ))
    }

    private func move(_ offsets: IndexSet, to destination: Int) {
        tabs.move(fromOffsets: offsets, toOffset: destination)
    }
}
