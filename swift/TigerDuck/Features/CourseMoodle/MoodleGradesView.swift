import MarkdownUI
import SwiftUI

struct MoodleGradesView: View {
    let store: MoodleCourseStore
    let open: (MoodleCourseAssignments.Entry) -> Void

    @Environment(AppEnvironment.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var expanded: Set<Int> = []

    var body: some View {
        List {
            if let grades = store.grades.value {
                let total = grades.total
                let items = grades.listed
                if total == nil, items.isEmpty {
                    EmptyStateView(icon: "chart.bar", title: String(localized: "course_moodle_grades_empty"))
                        .padding(.top, TigerDuckTheme.Spacing.xxl)
                        .centeredListRow()
                } else {
                    VStack(spacing: TigerDuckTheme.Spacing.lg) {
                        if let total {
                            MoodleGradeTotalCard(total: total, policy: app.preferences.visualStylePolicy)
                        }
                        if !items.isEmpty {
                            itemsCard(items)
                        }
                    }
                    .revealsAfterLoading()
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(
                        top: TigerDuckTheme.Spacing.xs,
                        leading: TigerDuckTheme.Spacing.lg,
                        bottom: TigerDuckTheme.Spacing.lg,
                        trailing: TigerDuckTheme.Spacing.lg
                    ))
                }
            } else {
                MoodleFirstLoadView(
                    failure: store.grades.isRefreshing ? nil : store.grades.failure,
                    layout: .rows(),
                    retry: { await store.refreshGrades() }
                )
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets())
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.backgroundPrimary)
        .moodleRefreshFailureNote(store.grades, hasContent: store.grades.value != nil)
        .moodleListChrome(
            title: String(localized: "course_detail_moodle_grades_label"),
            page: .gradeReport(courseId: store.courseId),
            load: store.grades.load,
            refresh: { await store.refreshGrades() }
        )
        .moodleAutoRefresh(every: store.grades.ttl, fetchedAt: { store.grades.fetchedAt }) {
            await store.refreshGrades()
        }
    }

    private func itemsCard(_ items: [MoodleGradeItem]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Divider().padding(.leading, MoodleGradeRow.textInset)
                }
                row(item)
            }
        }
        .presetCard(policy: app.preferences.visualStylePolicy)
    }

    @ViewBuilder
    private func row(_ item: MoodleGradeItem) -> some View {
        if let entry = assignment(of: item) {
            withActivityMenu(item) {
                Button {
                    open(entry)
                } label: {
                    MoodleGradeRow(item: item, accent: app.preferences.accentColor, isExpanded: .constant(false), opensAssignment: true)
                }
                .buttonStyle(.plain)
                .moodleRowHover()
            }
        } else {
            withActivityMenu(item) {
                MoodleGradeRow(item: item, accent: app.preferences.accentColor, isExpanded: isExpanded(item.id))
            }
        }
    }

    private func assignment(of item: MoodleGradeItem) -> MoodleCourseAssignments.Entry? {
        guard item.module == "assign", let cmid = item.cmid, item.itemNumber == 0 else { return nil }
        return store.assignments.list.first { $0.record.cmId == cmid }
    }

    @ViewBuilder
    private func withActivityMenu<Content: View>(
        _ item: MoodleGradeItem, @ViewBuilder content: () -> Content
    ) -> some View {
        let content = content()
        if let page = item.activityPage {
            content.contextMenu {
                Button {
                    Task { await openURL(page) }
                } label: {
                    Label(String(localized: "action_open_in_moodle"), systemImage: "arrow.up.right.square")
                }
            }
        } else {
            content
        }
    }

    private func isExpanded(_ id: Int) -> Binding<Bool> {
        Binding(
            get: { expanded.contains(id) },
            set: { isOn in
                if isOn { expanded.insert(id) } else { expanded.remove(id) }
            }
        )
    }
}

struct MoodleGradeTotalCard: View {
    let total: MoodleGradeItem
    let policy: VisualStylePolicy

    var body: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.xs) {
            Text(String(localized: "score_credit_total"))
                .font(TigerDuckTheme.Typography.caption)
                .foregroundStyle(Color.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: TigerDuckTheme.Spacing.sm) {
                Text(total.shownGrade ?? "")
                    .font(.system(.title2, design: .rounded).weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let max = total.maxText {
                    Text(verbatim: "/ \(max)")
                        .font(TigerDuckTheme.Typography.caption)
                        .monospacedDigit()
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize()
                }
            }
        }
        .padding(.vertical, TigerDuckTheme.Spacing.md)
        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
        .presetCard(policy: policy)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "score_credit_total"))
        .accessibilityValue(total.spokenGrade)
    }
}

struct MoodleGradeRow: View {
    let item: MoodleGradeItem
    let accent: Color
    @Binding var isExpanded: Bool
    var opensAssignment = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openMoodleLink) private var openMoodleLink
    @ScaledMetric(relativeTo: .body) private var nameMinWidth: CGFloat = 120

    static let textInset: CGFloat = TigerDuckTheme.Spacing.lg + iconWidth + TigerDuckTheme.Spacing.md
    private static let iconWidth: CGFloat = 28

    var body: some View {
        if opensAssignment || item.shownFeedback.isEmpty {
            summary
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(item.name)
                .accessibilityValue(item.spokenGrade)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { isExpanded.toggle() }
                } label: {
                    summary
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.name)
                .accessibilityValue(item.spokenGrade(isExpanded: isExpanded))
                if isExpanded {
                    feedback
                }
            }
        }
    }

    private var summary: some View {
        HStack(spacing: TigerDuckTheme.Spacing.md) {
            if dynamicTypeSize.isAccessibilitySize {
                gradeUnderName
            } else {
                ViewThatFits(in: .horizontal) {
                    gradeBesideName
                    gradeUnderName
                }
            }
            if opensAssignment {
                Image(systemName: MoodleAssignmentsView.rowAccessory)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.textSecondary.opacity(0.5))
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, TigerDuckTheme.Spacing.lg)
        .padding(.vertical, TigerDuckTheme.Spacing.md)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private var gradeBesideName: some View {
        HStack(alignment: .firstTextBaseline, spacing: TigerDuckTheme.Spacing.md) {
            icon
            name
                .frame(minWidth: 0, idealWidth: nameMinWidth, maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 2) {
                gradeText
                maxText
            }
            .fixedSize()
        }
    }

    private var gradeUnderName: some View {
        HStack(alignment: .firstTextBaseline, spacing: TigerDuckTheme.Spacing.md) {
            icon
            VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.xs) {
                name
                HStack(alignment: .firstTextBaseline, spacing: TigerDuckTheme.Spacing.sm) {
                    gradeText
                    maxText
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var icon: some View {
        Image(systemName: item.symbol)
            .font(TigerDuckTheme.Typography.body)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .foregroundStyle(.tint)
            .frame(width: Self.iconWidth)
    }

    private var name: some View {
        VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.xs) {
            Text(item.name)
                .font(TigerDuckTheme.Typography.body)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if !item.shownFeedback.isEmpty {
                Image(systemName: "text.bubble")
                    .font(TigerDuckTheme.Typography.caption)
                    .foregroundStyle(Color.textSecondary)
            }
        }
    }

    private var gradeText: some View {
        Text(item.shownGrade ?? "—")
            .font(.title3.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(item.shownGrade == nil ? Color.textSecondary : Color.textPrimary)
    }

    @ViewBuilder
    private var maxText: some View {
        if let max = item.maxText {
            Text(verbatim: "/ \(max)")
                .font(TigerDuckTheme.Typography.caption)
                .monospacedDigit()
                .foregroundStyle(Color.textSecondary)
        }
    }

    private var feedback: some View {
        Markdown(item.shownFeedback)
            .markdownTheme(.bulletin(accent: accent))
            .markdownTextStyle { FontSize(.em(0.88)) }
            .environment(\.openURL, OpenURLAction { url in
                openMoodleLink(url)
                return .handled
            })
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, Self.textInset)
            .padding(.trailing, TigerDuckTheme.Spacing.lg)
            .padding(.bottom, TigerDuckTheme.Spacing.md)
            .transition(.opacity)
    }
}

extension MoodleGradeItem {
    var symbol: String {
        switch module {
        case "assign": "doc.text"
        case "quiz": "checklist"
        default: "number"
        }
    }

    /// Points as Moodle writes them, "85.00", read without the zeros ending their decimals, as the
    /// assignment page shows a score. A letter, a percentage or a scale's word stays whole.
    var shownGrade: String? {
        guard isShown, let grade else { return nil }
        guard grade.wholeMatch(of: /-?[0-9]+([.,][0-9]+)?/) != nil else { return grade }
        return Self.withoutTrailingZeros(grade)
    }

    static func withoutTrailingZeros(_ number: String) -> String {
        guard number.contains(where: { $0 == "." || $0 == "," }) else { return number }
        var trimmed = number
        while trimmed.last == "0" { trimmed.removeLast() }
        if trimmed.last == "." || trimmed.last == "," { trimmed.removeLast() }
        return trimmed
    }

    var maxText: String? {
        guard isShown, let maxGrade, let grade, grade.wholeMatch(of: /-?[0-9]+([.,][0-9]+)?/) != nil else { return nil }
        return maxGrade.formatted(
            .number.grouping(.never).precision(.fractionLength(0...2)).locale(Locale(identifier: "en_US_POSIX"))
        )
    }

    var spokenGrade: String {
        guard let grade = shownGrade else { return String(localized: "course_moodle_grade_pending") }
        guard let maxText else { return grade }
        let maximum = String(format: String(localized: "course_moodle_grade_out_of"), maxText)
        return "\(grade), \(maximum)"
    }

    func spokenGrade(isExpanded: Bool) -> String {
        guard !shownFeedback.isEmpty else { return spokenGrade }
        let state = isExpanded
            ? String(localized: "course_moodle_grade_expanded")
            : String(localized: "course_moodle_grade_collapsed")
        return "\(spokenGrade), \(state)"
    }

    var activityPage: MoodlePage? {
        guard let module, let cmid, module.wholeMatch(of: /[a-z0-9_]+/) != nil else { return nil }
        return .module(module, cmid: cmid)
    }
}

extension MoodlePage {
    static func gradeReport(courseId: Int) -> MoodlePage {
        MoodlePage(path: "/grade/report/user/index.php?id=\(courseId)")
    }
}
