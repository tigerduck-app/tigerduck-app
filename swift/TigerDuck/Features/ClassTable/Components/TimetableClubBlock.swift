import SwiftUI

struct TimetableClubColumn: View {
    let viewModel: ClassTableViewModel
    let weekday: Int
    let periods: [TimetablePeriod]
    let metrics: TimetableCellMetrics
    let drawsPeriodTiles: Bool
    let policy: VisualStylePolicy

    var body: some View {
        let blocks = ClassTableClubLayout.blocks(
            ClassTableClubLayout.segments(
                of: viewModel.grid.clubs[weekday] ?? [],
                courses: ClassTableClubLayout.courseTimes(viewModel.grid.courses, weekday: weekday)
            ),
            periods: periods.compactMap(\.minutes),
            rowPitch: metrics.cellHeight + metrics.rowSpacing,
            cellHeight: metrics.cellHeight
        )
        let columnActivities = blocks.map(\.segment.occurrence)
        ZStack(alignment: .top) {
            ForEach(blocks) { block in
                TimetableClubBlock(
                    viewModel: viewModel, block: block, columnActivities: columnActivities, metrics: metrics,
                    drawsPeriodTiles: drawsPeriodTiles, policy: policy
                )
                .frame(height: block.height)
                .offset(y: block.top)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

struct TimetableClubBlock: View {
    let viewModel: ClassTableViewModel
    let block: ClassTableClubLayout.Block
    let columnActivities: [ClubOccurrence]
    let metrics: TimetableCellMetrics
    let drawsPeriodTiles: Bool
    let policy: VisualStylePolicy

    static let barWidth: CGFloat = 3

    var body: some View {
        let club = block.segment.occurrence
        let color = Color(hex: UInt(club.color))
        let shape = RoundedRectangle(
            cornerRadius: drawsPeriodTiles ? TigerDuckTheme.CornerRadius.xs : TigerDuckTheme.CornerRadius.sm
        )
        shape
            .fill(policy.classTableCourseFill(color).opacity(club.isIgnored ? TimetableFade.fill : 1))
            .background(Color.backgroundPrimary, in: shape)
            .overlay(alignment: .leading) {
                color.opacity(club.isIgnored ? TimetableFade.fill : 1).frame(width: Self.barWidth)
            }
            .clipShape(shape)
            .overlay {
                if block.showsName {
                    Text(club.clubName)
                        .timetableBlockName(metrics: metrics, policy: policy, lineLimit: block.showsLocation ? 3 : 2)
                        .opacity(club.isIgnored ? TimetableFade.text : 1)
                        .padding(.leading, Self.barWidth)
                        .padding(.bottom, block.showsLocation ? metrics.roomHintSize + 2 : 0)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if block.showsLocation {
                    Text(club.location)
                        .timetableBlockRoom(metrics: metrics, policy: policy)
                        .opacity(club.isIgnored ? TimetableFade.text : 1)
                        .padding(.leading, Self.barWidth + 3)
                        .padding(.bottom, 2)
                        .padding(.trailing, 3)
                }
            }
            .scrollSafeTapAction {
                viewModel.selectClubs(ClassTableClubLayout.overlapping(club, among: columnActivities))
            }
            .accessibilityLabel(Text(Self.spoken(club)))
            .appContextMenu(isEnabled: viewModel.shownPerson == nil, preview: shape) {
                Self.menu(club, viewModel: viewModel, signIn: AccountSession.school.currentSignIn)
            }
    }

    static func menu(_ club: ClubOccurrence, viewModel: ClassTableViewModel, signIn: SignIn) -> [ContextMenuSection] {
        let feed = viewModel.grid.clubFeed
        let ignore = club.isIgnored
            ? ContextMenuRow(String(localized: "class_table_club_ignore_activity_undo"), systemImage: "arrow.uturn.backward") {
                feed.setIgnored(false, club, for: signIn)
            }
            : ContextMenuRow(String(localized: "class_table_club_ignore_activity"), systemImage: "archivebox") {
                feed.setIgnored(true, club, for: signIn)
            }
        return [
            ContextMenuSection(rows: [
                ContextMenuRow(String(localized: "class_table_club_color_picker_title"), systemImage: "paintpalette") {
                    viewModel.editor.dialogs.clubToRecolor = .init(id: club.clubID, name: club.clubName)
                },
                ignore,
            ]),
            ContextMenuSection(rows: [
                ContextMenuRow(
                    String(localized: "class_table_club_unsubscribe_action"), systemImage: "minus.circle", isDestructive: true
                ) {
                    feed.subscriptions.unsubscribe(club.clubID, for: signIn)
                },
            ]),
        ]
    }

    static func spoken(_ club: ClubOccurrence) -> String {
        let ignored = club.isIgnored ? [String(localized: "a11y_class_table_club_ignored")] : []
        return ([club.clubName] + ignored + club.spokenDetails).joined(separator: ", ")
    }
}
