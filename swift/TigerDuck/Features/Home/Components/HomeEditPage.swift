import SwiftUI

/// Home while it is being arranged. A section with live content shows only its outline, so the
/// order reads at a glance and nothing loads or updates; the edit controls are all that respond.
struct HomeEditPage: View {
    let viewModel: HomeViewModel
    let sections: [HomeSection]
    let scrollAnchor: HomeScrollAnchor

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drag = ReorderDrag(.column)

    var body: some View {
        ScrollView {
            VStack(spacing: TigerDuckTheme.Spacing.lg) {
                ForEach(sections) { section in
                    sectionCell(section)
                }
            }
            .padding(.top, TigerDuckTheme.Spacing.lg)
            .padding(.bottom, TigerDuckTheme.Spacing.xxl)
            .reorderArea(drag, ids: sections.map(\.id))
        }
        .homeScrollTop(in: scrollAnchor)
    }

    private func sectionCell(_ section: HomeSection) -> some View {
        // The handle sits above the outline, which is mostly its header, instead of covering it.
        VStack(spacing: 0) {
            SectionDragHandle()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(section.displayTitle)
                .reorderAccessibilityActions(
                    section.id,
                    shown: sections.map(\.id),
                    currentIDs: sectionIDs,
                    moveAction: moveSections,
                    onPersist: viewModel.layout.saveSectionLayout
                )
            sectionOutline(section)
        }
        .contentShape(Rectangle())
        .reorderHandle(section.id, among: sections.map(\.id), in: drag) { id, target in
            ReorderMove.move(id, onto: target, in: sectionIDs(), moveAction: moveSections)
            viewModel.layout.saveSectionLayout()
        }
        .overlay(alignment: .topTrailing) {
            Button {
                withAnimation(reduceMotion ? nil : .smoothSpring) {
                    viewModel.layout.removeSection(section)
                }
            } label: {
                RemoveBadge()
            }
            .accessibilityLabel(String(localized: "action_remove"))
            .accessibilityValue(section.displayTitle)
            .padding(.trailing, TigerDuckTheme.Spacing.lg)
            .opacity(drag.heldID == section.id ? 0 : 1)
        }
        .homeScrollAnchor(section.id, in: scrollAnchor)
        .reorderItem(section.id, in: drag, plate: ReorderPlate(
            shape: AnyShape(RoundedRectangle(cornerRadius: TigerDuckTheme.CornerRadius.lg, style: .continuous)), scale: 1.02
        ))
    }

    private func sectionIDs() -> [String] {
        viewModel.layout.sections.map(\.id)
    }

    private func moveSections(_ offsets: IndexSet, to destination: Int) {
        viewModel.layout.sections.move(fromOffsets: offsets, toOffset: destination)
    }

    @ViewBuilder
    private func sectionOutline(_ section: HomeSection) -> some View {
        switch section.type {
        case .todayCourses, .upcomingAssignments:
            SectionPlaceholder(section: section)
        case .quickWidgets, .custom:
            VStack(spacing: TigerDuckTheme.Spacing.sm) {
                SectionHeader(title: section.title)
                    .accessibilityHidden(true)
                WidgetGridView(
                    widgets: Binding(
                        get: { viewModel.layout.sections.first { $0.id == section.id }?.widgets ?? [] },
                        set: { newWidgets in
                            if let index = viewModel.layout.sections.firstIndex(where: { $0.id == section.id }) {
                                viewModel.layout.sections[index].widgets = newWidgets
                            }
                        }
                    ),
                    isEditing: true,
                    onRemove: { widget in
                        withAnimation(reduceMotion ? nil : .smoothSpring) {
                            viewModel.layout.removeWidget(from: section.id, widget: widget)
                        }
                    },
                    onReorder: viewModel.layout.saveSectionLayout
                )
            }
        }
    }
}

private extension HomeSection {
    /// The time machine's live header always reads the current language's title.
    var displayTitle: String { type == .todayCourses ? type.defaultTitle : title }
}

/// The header of a section with live content and the shape of its rows.
private struct SectionPlaceholder: View {
    let section: HomeSection

    @ScaledMetric private var lineHeight: CGFloat = 10
    @ScaledMetric private var pickerHeight: CGFloat = 32

    var body: some View {
        VStack(spacing: TigerDuckTheme.Spacing.sm) {
            SectionHeader(title: section.displayTitle)
                .accessibilityHidden(true)

            Group {
                if section.type == .todayCourses {
                    card
                    Capsule()
                        .fill(Color.emptyCellFill)
                        .frame(height: TimeSliderMetrics.fluidTrackHeight)
                } else {
                    Capsule()
                        .fill(Color.emptyCellFill)
                        .frame(height: pickerHeight)
                    ForEach(0..<3, id: \.self) { _ in card }
                }
            }
            .padding(.horizontal, TigerDuckTheme.Spacing.lg)
            .accessibilityHidden(true)
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.sm) {
            line.padding(.trailing, TigerDuckTheme.Spacing.xxl * 3)
            line
        }
        .cardPadding()
        .presetCard()
    }

    private var line: some View {
        Capsule()
            .fill(Color.emptyCellFill)
            .frame(maxWidth: .infinity)
            .frame(height: lineHeight)
    }
}

private struct SectionDragHandle: View {
    var body: some View {
        HStack(spacing: TigerDuckTheme.Spacing.xs) {
            Image(systemName: "line.3.horizontal")
                .font(.caption.weight(.bold))
            Text(String(localized: "home_section_drag_hint"))
                .font(TigerDuckTheme.Typography.caption2)
        }
        .foregroundStyle(Color.textSecondary)
        .padding(.horizontal, TigerDuckTheme.Spacing.md)
        .padding(.vertical, TigerDuckTheme.Spacing.xs)
        .background(
            Capsule().fill(Color(.systemGray5))
        )
        .padding(.top, TigerDuckTheme.Spacing.xs)
    }
}
