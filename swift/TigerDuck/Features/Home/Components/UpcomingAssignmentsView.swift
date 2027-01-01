import SwiftUI

/// Home is one `List`, so each assignment is a row that takes the system's `.swipeActions`.
struct UpcomingAssignmentsView: View {
    let assignments: [AssignmentStore.Assignment]
    let policy: VisualStylePolicy
    var courses: [CourseStore.Course] = []
    var filter: AssignmentFilter = .incomplete
    var grades = AssignmentGrades()
    var showsScores = false
    var asListRows = false
    /// Where the rows report their tops, as rows of Home's section `scrollSectionID`.
    var scrollAnchor: HomeScrollAnchor? = nil
    var scrollSectionID = ""
    var onArchive: ((AssignmentStore.Assignment) -> Void)? = nil
    var onUnarchive: ((AssignmentStore.Assignment) -> Void)? = nil
    var onIgnoreCourse: ((AssignmentStore.Assignment, Bool) -> Void)? = nil
    var onOpen: (AssignmentStore.Assignment) -> Void = { _ in }

    @State private var ticker = MinuteTicker(interval: 60)
    @Environment(\.openURL) private var openURL

    private var courseByNo: [String: CourseStore.Course] {
        Dictionary(courses.map { ($0.courseNo, $0) }, uniquingKeysWith: { first, _ in first })
    }

    var body: some View {
        let _ = ticker.tick
        let now = AppClock.now()
        let rows = assignments.homeOrdered(now: now, filter: filter)
        if asListRows {
            listRows(rows, policy: policy)
        } else {
            switch policy.assignmentRowStyle {
            case .card:
                cardLayout(rows: rows, policy: policy)
            case .groupedList:
                groupedListLayout(rows: rows, policy: policy)
            }
        }
    }

    private func listRows(_ rows: [AssignmentStore.Assignment], policy: VisualStylePolicy) -> some View {
        ForEach(Array(rows.enumerated()), id: \.element.assignmentId) { index, assignment in
            let isFirst = index == 0
            let isLast = index == rows.count - 1
            let isCard = policy.assignmentRowStyle == .card
            let gap = isCard ? TigerDuckTheme.Spacing.sm / 2 : 0
            Button { onOpen(assignment) } label: {
                if isCard {
                    assignmentRow(assignment, policy: policy).presetCard()
                } else {
                    groupedRow(assignment: assignment, policy: policy, isFirst: isFirst, isLast: isLast)
                }
            }
            .buttonStyle(.plain)
            .revealsWhenNew(assignment.assignmentId)
            // The menu also names the icon-only swipe action for VoiceOver, Voice Control and
            // Switch Control, which the system leaves unnamed.
            .appContextMenu(preview: RoundedRectangle(cornerRadius: isCard ? TigerDuckTheme.CornerRadius.lg : 0)) {
                menuSections(for: assignment)
            }
            .homeScrollRow(scrollSectionID, in: scrollAnchor)
            // A List applies a row's insets only when it configures the row's cell, which a row that
            // stays while others come, go or move can wait seconds for, so spacing that follows the
            // row's place in the list is padding.
            .padding(.top, isFirst ? TigerDuckTheme.Spacing.sm : gap)
            .padding(.bottom, isLast ? 0 : gap)
            .homeListRow(top: 0, horizontal: TigerDuckTheme.Spacing.lg)
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                if let action = ignoreAction(for: assignment) { swipeButton(action) }
            }
        }
    }

    /// One row of the grouped style's rounded container. The container shape runs past the row's
    /// top and bottom edges where a neighbour continues it, and the row clips it there.
    private func groupedRow(
        assignment: AssignmentStore.Assignment,
        policy: VisualStylePolicy,
        isFirst: Bool,
        isLast: Bool
    ) -> some View {
        let overhang = TigerDuckTheme.CornerRadius.lg
        return assignmentRow(assignment, policy: policy, isFirst: isFirst)
            .background(
                Color.clear
                    .presetGroupedListContainer(policy: policy)
                    .padding(.top, isFirst ? 0 : -overhang)
                    .padding(.bottom, isLast ? 0 : -overhang)
                    .clipped()
            )
            .overlay(alignment: .bottom) {
                if !isLast {
                    Divider()
                        .padding(.leading, TigerDuckTheme.Spacing.lg)
                }
            }
    }

    /// Only this term's courses take a course's ignore, as on the class table.
    func menuSections(for assignment: AssignmentStore.Assignment) -> [ContextMenuSection] {
        var rows = [ignoreAction(for: assignment)].compactMap { $0 }.map {
            ContextMenuRow($0.label, systemImage: $0.systemImage, perform: $0.action)
        }
        if assignment.moodleOpenURL != nil {
            rows.append(.openInMoodle {
                Task { await openURL(assignment) }
            })
        }
        guard let onIgnoreCourse, (assignment.semester ?? SchoolTerms.current) == SchoolTerms.current else {
            return [ContextMenuSection(rows: rows)]
        }
        let course = assignment.isIgnoredByCourse
            ? ContextMenuRow(String(localized: "assignment_ignore_course_undo"), systemImage: "eye") { onIgnoreCourse(assignment, false) }
            : ContextMenuRow(String(localized: "assignment_ignore_course"), systemImage: "eye.slash") {
                onIgnoreCourse(assignment, true)
            }
        return [ContextMenuSection(rows: rows), ContextMenuSection(rows: [course])]
    }

    private func swipeButton(_ action: SwipeActionDescriptor) -> some View {
        Button(action: action.action) {
            Label(action.label, systemImage: action.systemImage)
                .labelStyle(.iconOnly)
        }
        .tint(action.tint)
    }

    private func cardLayout(rows: [AssignmentStore.Assignment], policy: VisualStylePolicy) -> some View {
        VStack(spacing: TigerDuckTheme.Spacing.sm) {
            ForEach(rows, id: \.assignmentId) { assignment in
                assignmentRow(assignment, policy: policy)
                    .presetCard()
                    .padding(.horizontal, TigerDuckTheme.Spacing.lg)
            }
        }
    }

    private func groupedListLayout(rows: [AssignmentStore.Assignment], policy: VisualStylePolicy) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.assignmentId) { index, assignment in
                assignmentRow(assignment, policy: policy, isFirst: index == 0)

                if index < rows.count - 1 {
                    Divider()
                        .padding(.leading, TigerDuckTheme.Spacing.lg)
                }
            }
        }
        .presetGroupedListContainer(policy: policy)
        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
    }

    /// A submitted assignment, or one its course's ignore covers, takes no mark of its own.
    func ignoreAction(for assignment: AssignmentStore.Assignment) -> SwipeActionDescriptor? {
        guard !assignment.isIgnoredByCourse, !assignment.isCompleted else { return nil }
        let gray = Color(.systemGray)
        return assignment.isArchived
            ? SwipeActionDescriptor(label: String(localized: "assignment_ignore_undo"), systemImage: "eye", tint: gray) { onUnarchive?(assignment) }
            : SwipeActionDescriptor(label: String(localized: "assignment_ignore"), systemImage: "eye.slash", tint: gray) { onArchive?(assignment) }
    }

    private func assignmentRow(
        _ assignment: AssignmentStore.Assignment, policy: VisualStylePolicy, isFirst: Bool = true
    ) -> some View {
        let course = courseByNo[assignment.courseNo]
        let isCard = policy.assignmentRowStyle == .card
        let isGraded = grades.isGraded(assignment)
        let corner = UnevenRoundedRectangle(
            topTrailingRadius: isCard || isFirst ? TigerDuckTheme.CornerRadius.lg : 0, style: .continuous
        )
        return TimelineView(DueDateSchedule(dueDates: [assignment.dueDate].compactMap { $0.map(AppClock.realTime(forApp:)) })) { _ in
            let now = AppClock.now()
            UpcomingAssignmentRow(
                assignment: assignment, course: course, now: now, policy: policy, isGraded: isGraded,
                shownGrade: showsScores ? grades.grade(of: assignment) : nil
            )
            .padding(.horizontal, TigerDuckTheme.Spacing.lg)
            .padding(.vertical, isCard ? TigerDuckTheme.Spacing.lg : TigerDuckTheme.Spacing.md)
            .overlay { AssignmentRibbon(status: assignment.status(now: now), isGraded: isGraded).clipShape(corner) }
        }
    }
}

struct SwipeActionDescriptor {
    let label: String
    let systemImage: String
    let tint: Color
    let action: () -> Void
}
